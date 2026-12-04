#!/usr/bin/env python3
from __future__ import annotations
import argparse
import shutil
import struct
from pathlib import Path

LC_SEGMENT_64 = 0x19
LC_DYLD_CHAINED_FIXUPS = 0x80000034

DYLD_CHAINED_PTR_ARM64E = 1
DYLD_CHAINED_PTR_64 = 2
DYLD_CHAINED_PTR_64_OFFSET = 6

class MachO64:
    def __init__(self, data: bytearray) -> None:
        self.data = data
        magic = struct.unpack_from("<I", data, 0)[0]
        if magic != 0xFEEDFACF:
            raise RuntimeError(f"Expected plain arm64 Mach-O (0xFEEDFACF), got 0x{magic:08x}")
        cputype = struct.unpack_from("<I", data, 4)[0]
        if cputype != 0x0100000C:
            raise RuntimeError(f"Expected arm64 cputype, got 0x{cputype:08x}")

        ncmds, sizeofcmds = struct.unpack_from("<II", data, 16)
        self.segments = []
        self.sections = {}
        self.image_base = None
        self.chained_fixups_off = None
        self.ptr_formats = {}

        off = 32
        end = off + sizeofcmds
        if end > len(data):
            raise RuntimeError("Load commands exceed file bounds")

        for _ in range(ncmds):
            cmd, cmdsize = struct.unpack_from("<II", data, off)
            if cmd == LC_SEGMENT_64:
                segname = data[off + 8 : off + 24].split(b"\x00", 1)[0].decode("ascii", "replace")
                vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", data, off + 24)
                nsects = struct.unpack_from("<I", data, off + 64)[0]
                if segname == "__TEXT" and self.image_base is None:
                    self.image_base = vmaddr
                self.segments.append((segname, vmaddr, vmsize, fileoff, filesize))
                sec_off = off + 72
                for _ in range(nsects):
                    sname = data[sec_off : sec_off + 16].split(b"\x00", 1)[0].decode("ascii", "replace")
                    s_seg = data[sec_off + 16 : sec_off + 32].split(b"\x00", 1)[0].decode("ascii", "replace")
                    s_addr, s_size, s_off = struct.unpack_from("<QQI", data, sec_off + 32)
                    self.sections[(s_seg, sname)] = (s_addr, s_size, s_off)
                    sec_off += 80
            elif cmd == LC_DYLD_CHAINED_FIXUPS:
                doff, dsz = struct.unpack_from("<II", data, off + 8)
                self.chained_fixups_off = (doff, dsz)
            off += cmdsize

        if self.image_base is None:
            raise RuntimeError("Missing __TEXT segment / image base")
        if self.chained_fixups_off is not None:
            self._parse_chained_formats()

    def _parse_chained_formats(self) -> None:
        doff, _ = self.chained_fixups_off
        starts_in_image = struct.unpack_from("<I", self.data, doff + 4)[0]
        base = doff + starts_in_image
        seg_count = struct.unpack_from("<I", self.data, base)[0]
        seg_offs = struct.unpack_from(f"<{seg_count}I", self.data, base + 4)
        for idx, so in enumerate(seg_offs):
            if so:
                ptr_fmt, seg_off = struct.unpack_from("<HQ", self.data, base + so + 6)
                self.ptr_formats[idx] = (ptr_fmt, seg_off)

    def va_to_off(self, va: int) -> int:
        for _name, vmaddr, vmsize, fileoff, filesize in self.segments:
            if vmaddr <= va < vmaddr + vmsize:
                rel = va - vmaddr
                if rel >= filesize:
                    raise RuntimeError(f"VA 0x{va:x} falls in zerofill")
                return fileoff + rel
        raise RuntimeError(f"Unmapped VA 0x{va:x}")

    def off_to_va(self, fileoff: int) -> int:
        for _name, vmaddr, _vmsize, seg_foff, seg_fsz in self.segments:
            if seg_foff <= fileoff < seg_foff + seg_fsz:
                return vmaddr + (fileoff - seg_foff)
        raise RuntimeError(f"Unmapped file offset 0x{fileoff:x}")

    def decode_ptr(self, fileoff: int, mask_low_bits: int = 0) -> int:
        raw = struct.unpack_from("<Q", self.data, fileoff)[0]
        if raw == 0:
            return 0
        ptr_fmt = None
        for idx, (_name, _va, _vs, s_off, s_sz) in enumerate(self.segments):
            if s_off <= fileoff < s_off + s_sz and idx in self.ptr_formats:
                ptr_fmt = self.ptr_formats[idx][0]
                break

        if ptr_fmt == DYLD_CHAINED_PTR_64_OFFSET:
            if (raw >> 63) & 1:
                raise RuntimeError(f"Unexpected bound/imported pointer at 0x{fileoff:x}")
            target = self.image_base + (raw & 0xFFFFFFFFF)
        elif ptr_fmt == DYLD_CHAINED_PTR_64:
            if (raw >> 63) & 1:
                raise RuntimeError(f"Unexpected bound/imported pointer at 0x{fileoff:x}")
            target = raw & 0xFFFFFFFFF
        elif ptr_fmt == DYLD_CHAINED_PTR_ARM64E:
            auth = (raw >> 63) & 1
            bind = (raw >> 62) & 1
            if bind:
                raise RuntimeError(f"Unexpected bound pointer at 0x{fileoff:x}")
            if auth:
                target = self.image_base + (raw & 0xFFFFFFFF)
            else:
                target = raw & 0x7FFFFFFFFFF
        elif ptr_fmt is None:
            target = raw
        else:
            raise RuntimeError(f"Unsupported chained pointer format {ptr_fmt}")

        if mask_low_bits:
            target &= ~mask_low_bits
        return target

    def read_cstr(self, va: int) -> bytes:
        off = self.va_to_off(va)
        end = self.data.find(b"\x00", off)
        if end < 0:
            raise RuntimeError(f"Unterminated string at VA 0x{va:x}")
        return bytes(self.data[off:end])

def decode_adrp_off(pc_va: int, insn: int) -> int:
    imm = (((insn >> 5) & 0x7FFFF) << 2) | ((insn >> 29) & 3)
    if imm & (1 << 20):
        imm -= 1 << 21
    return (pc_va & ~0xFFF) + (imm << 12)

def find_objc_stubs(mo: MachO64) -> dict[bytes, int]:
    sec = mo.sections.get(("__TEXT", "__objc_stubs"))
    if not sec:
        raise RuntimeError("Missing (__TEXT,__objc_stubs) section")
    s_va, s_sz, s_off = sec
    if s_sz % 32 != 0:
        raise RuntimeError("Unexpected __objc_stubs entry alignment")

    stubs: dict[bytes, list[int]] = {}
    for rel in range(0, s_sz, 32):
        stub_va = s_va + rel
        w0, w1 = struct.unpack_from("<II", mo.data, s_off + rel)
        if (w0 & 0x9F00001F) != 0x90000001 or (w1 & 0xFFC003FF) != 0xF9400021:
            continue
        page = decode_adrp_off(stub_va, w0)
        imm12 = ((w1 >> 10) & 0xFFF) * 8
        selref_va = page + imm12
        sel_str_va = mo.decode_ptr(mo.va_to_off(selref_va))
        if sel_str_va:
            name = mo.read_cstr(sel_str_va)
            stubs.setdefault(name, []).append(stub_va)

    resolved: dict[bytes, int] = {}
    for target in (b"bs_map:", b"bs_compactMap:"):
        hits = stubs.get(target, [])
        if len(hits) > 1:
            raise RuntimeError(f"Ambiguous selector stub for {target.decode()}")
        if len(hits) == 0:
            raise RuntimeError(f"Required selector stub missing: {target.decode()}")
        resolved[target] = hits[0]
    return resolved

def find_method_imp_bounds(mo: MachO64, target_class: bytes, target_sel: bytes) -> tuple[int, int]:
    sec = mo.sections.get(("__DATA_CONST", "__objc_classlist")) or mo.sections.get(("__DATA", "__objc_classlist"))
    if not sec:
        raise RuntimeError("Missing __objc_classlist section")
    c_va, c_sz, c_off = sec

    all_imps: list[int] = []
    found_imp = None

    for pos in range(c_off, c_off + c_sz, 8):
        cls_va = mo.decode_ptr(pos)
        if not cls_va:
            continue
        cls_off = mo.va_to_off(cls_va)
        ro_va = mo.decode_ptr(cls_off + 32, mask_low_bits=7)
        if not ro_va:
            continue
        ro_off = mo.va_to_off(ro_va)
        name_va = mo.decode_ptr(ro_off + 24)
        if not name_va:
            continue
        cls_name = mo.read_cstr(name_va)
        mlist_va = mo.decode_ptr(ro_off + 32)
        if not mlist_va:
            continue
        ml_off = mo.va_to_off(mlist_va)
        entsize_flags, count = struct.unpack_from("<II", mo.data, ml_off)
        entsize = entsize_flags & 0xFFFF
        is_relative = (entsize_flags & 0x80000000) != 0
        is_direct_sel = (entsize_flags & 0x40000000) != 0

        is_target_cls = cls_name == target_class
        entry_off = ml_off + 8
        for _ in range(count):
            if is_relative:
                name_rel, _types_rel, imp_rel = struct.unpack_from("<iii", mo.data, entry_off)
                imp_va = mo.off_to_va(entry_off + 8) + imp_rel
                all_imps.append(imp_va)
                if is_target_cls:
                    sel_field_va = mo.off_to_va(entry_off) + name_rel
                    if is_direct_sel:
                        sel_va = sel_field_va
                    else:
                        sel_va = mo.decode_ptr(mo.va_to_off(sel_field_va))
                    if mo.read_cstr(sel_va) == target_sel:
                        if found_imp is not None:
                            raise RuntimeError("Duplicate target method")
                        found_imp = imp_va
            else:
                sel_va = mo.decode_ptr(entry_off)
                imp_va = mo.decode_ptr(entry_off + 16)
                all_imps.append(imp_va)
                if is_target_cls and mo.read_cstr(sel_va) == target_sel:
                    if found_imp is not None:
                        raise RuntimeError("Duplicate target method")
                    found_imp = imp_va
            entry_off += entsize

    if found_imp is None:
        raise RuntimeError(f"Target class/method missing: {target_class.decode()} {target_sel.decode()}")

    text_va, text_sz, _ = mo.sections[("__TEXT", "__text")]
    text_end = text_va + text_sz
    later_imps = [v for v in all_imps if v > found_imp]
    end_va = min(later_imps) if later_imps else text_end
    if end_va > text_end:
        end_va = text_end
    return found_imp, end_va

def patch_backboardd(in_path: Path, out_path: Path) -> None:
    if in_path.resolve() == out_path.resolve():
        raise RuntimeError("Output must be a new path")

    buf = bytearray(in_path.read_bytes())
    mo = MachO64(buf)
    stubs = find_objc_stubs(mo)
    bs_map_va = stubs[b"bs_map:"]
    bs_compact_va = stubs[b"bs_compactMap:"]

    fn_start, fn_end = find_method_imp_bounds(
        mo,
        b"BKHIDUISensorServiceMatchingWrapper",
        b"matcher:servicesDidMatch:",
    )

    map_calls: list[int] = []
    compact_calls: list[int] = []
    for va in range(fn_start, fn_end, 4):
        off = mo.va_to_off(va)
        insn = struct.unpack_from("<I", buf, off)[0]
        if (insn & 0xFC000000) == 0x94000000:
            imm26 = insn & 0x3FFFFFF
            if imm26 & (1 << 25):
                imm26 -= 1 << 26
            target = va + imm26 * 4
            if target == bs_map_va:
                map_calls.append(va)
            elif target == bs_compact_va:
                compact_calls.append(va)

    if len(map_calls) == 0 and len(compact_calls) >= 1:
        print("UI-sensor wrapper callback is already compacting nil results.")
        shutil.copy2(in_path, out_path)
        return

    if len(map_calls) != 1:
        raise RuntimeError(
            f"Unexpected target call graph in matcher:servicesDidMatch: "
            f"(bs_map={len(map_calls)}, bs_compactMap={len(compact_calls)})"
        )

    call_va = map_calls[0]
    delta = bs_compact_va - call_va
    if delta % 4 != 0 or not (-(1 << 27) <= delta < (1 << 27)):
        raise RuntimeError("Replacement call out of BL range")
    new_insn = 0x94000000 | ((delta // 4) & 0x3FFFFFF)
    struct.pack_into("<I", buf, mo.va_to_off(call_va), new_insn)

    out_path.write_bytes(buf)
    print(f"UI-sensor wrapper callback: bs_map: -> bs_compactMap: at VA 0x{call_va:x}")
    print(f"Wrote {out_path} ({len(buf)} bytes, size unchanged); sign before deployment.")

def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("input_backboardd", type=Path)
    ap.add_argument("output_backboardd", type=Path)
    args = ap.parse_args()
    patch_backboardd(args.input_backboardd, args.output_backboardd)

if __name__ == "__main__":
    main()
