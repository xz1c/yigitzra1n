#!/usr/bin/env python3
from __future__ import annotations
import argparse
import os
import platform
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent


def _ldid_bin() -> str:
    return shutil.which("ldid") or str(ROOT_DIR / "tools/host_bin/linux-x86_64/ldid")


def _extract_entitlements(path: Path) -> bytes:
    if platform.system() == "Darwin":
        return subprocess.check_output(
            ["codesign", "-d", "--entitlements", "-", "--xml", str(path)],
            stderr=subprocess.DEVNULL,
        )
    out = subprocess.check_output([_ldid_bin(), "-e", str(path)], stderr=subprocess.DEVNULL)
    return out


def _sign_adhoc(path: Path, bundle_id: str, ent_path: Path) -> None:
    if platform.system() == "Darwin":
        subprocess.run(
            ["codesign", "-f", "-s", "-", "-i", bundle_id, "--entitlements", str(ent_path), str(path)],
            check=True,
            capture_output=True,
        )
    else:
        subprocess.run(
            [_ldid_bin(), "-Cadhoc", f"-I{bundle_id}", f"-S{ent_path}", "-Hsha256", str(path)],
            check=True,
            capture_output=True,
        )

PATCH_OFFSET = 0x09FF6E0
ORIG_BYTES = bytes.fromhex("fd7bbfa9fd030091")
REPL_BYTES = bytes.fromhex("00008052c0035fd6")

def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--in", dest="inp", required=True, help="Input stock locationd binary")
    ap.add_argument("--out", dest="out", required=True, help="Output patched locationd binary")
    args = ap.parse_args()

    inp = Path(args.inp)
    out = Path(args.out)

    ent_xml = _extract_entitlements(inp)

    buf = bytearray(inp.read_bytes())
    cur = bytes(buf[PATCH_OFFSET : PATCH_OFFSET + len(ORIG_BYTES)])
    if cur != REPL_BYTES:
        if cur != ORIG_BYTES:
            raise RuntimeError(
                f"Unexpected bytes in locationd @ 0x{PATCH_OFFSET:x}: got={cur.hex()} expected={ORIG_BYTES.hex()}"
            )
        buf[PATCH_OFFSET : PATCH_OFFSET + len(REPL_BYTES)] = REPL_BYTES

    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(buf)

    tmp_dir = ROOT_DIR / "build/.tmp"
    tmp_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(suffix=".ent.plist", delete=False, dir=tmp_dir) as tf:
        tf.write(ent_xml)
        ent_path = Path(tf.name)
    try:
        _sign_adhoc(out, "com.apple.locationd", ent_path)
    finally:
        ent_path.unlink(missing_ok=True)

    print(f"[+] Patched and signed locationd -> {out} ({out.stat().st_size} B)")

if __name__ == "__main__":
    main()
