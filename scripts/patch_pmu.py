#!/usr/bin/env python3
from __future__ import annotations
import argparse
import base64
import hashlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
import pyimg4

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import usb_ssh
from patch_thermal_plist import patch_thermal_bytes

WIFI_ORIG_CBZ = (0x1DB1C94, bytes.fromhex("800000b4"))
WIFI_ORIG_LDR = (0x1DB1D98, bytes.fromhex("680240f9084140f9"))
POSM_NULL_GUARD = (0x15EADBC, bytes.fromhex("000100b4"))

def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def verify_v22_kernel_im4p(path: Path) -> tuple[bytes, str]:
    raw = path.read_bytes()
    im = pyimg4.IM4P(raw)
    if im.fourcc != "krnl":
        raise RuntimeError(f"Expected krnl IM4P, got {im.fourcc!r}: {path}")
    if not im.payload.extra or len(im.payload.extra) != 49152:
        raise RuntimeError(f"Missing 49152-byte KPP extra in {path}")
    im.payload.decompress()
    dec = bytes(im.payload.data)
    if b"com.apple.driver.AppleD2255PMU" not in dec:
        raise RuntimeError(f"Kernelcache does not contain AppleD2255PMU: {path}")
    for off, exp in (WIFI_ORIG_CBZ, WIFI_ORIG_LDR):
        got = dec[off : off + len(exp)]
        if got != exp:
            raise RuntimeError(f"Kernelcache still has legacy no-PMU Wi-Fi patch at 0x{off:x}: {got.hex()}")
    posm_off, posm_exp = POSM_NULL_GUARD
    posm_got = dec[posm_off : posm_off + len(posm_exp)]
    if posm_got != posm_exp:
        raise RuntimeError(f"Kernelcache missing AppleARMPMU storePosmState NULL guard at 0x{posm_off:x}: {posm_got.hex()}")
    return raw, sha256_bytes(dec)

def verify_v22_dt_im4p(path: Path) -> tuple[bytes, str]:
    raw = path.read_bytes()
    im = pyimg4.IM4P(raw)
    if im.fourcc != "dtre":
        raise RuntimeError(f"Expected dtre IM4P, got {im.fourcc!r}: {path}")
    im.payload.decompress()
    dec = bytes(im.payload.data)
    if b"pmu,d2255\x00" not in dec:
        raise RuntimeError(f"DeviceTree missing pmu,d2255 compatible: {path}")
    if b"function-reg_on\x00" not in dec:
        raise RuntimeError(f"DeviceTree missing restored wlan function-reg_on: {path}")
    if b"function-mesa_pwr\x00" in dec or b"function-mesa_pwr1v8\x00" in dec:
        raise RuntimeError(f"DeviceTree still enables mesa power rails: {path}")
    return raw, sha256_bytes(dec)

def ssh_run(host: str, pw: str, opts: list[str], cmd: str, timeout: int = 30) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["sshpass", "-p", pw, "ssh", *opts, f"root@{host}", cmd],
        capture_output=True,
        text=True,
        timeout=timeout,
    )

def scp_get(host: str, pw: str, opts: list[str], remote: str, local: Path, timeout: int = 60) -> None:
    scp_opts = [o if o != "-p" else "-P" for o in opts]
    subprocess.run(
        ["sshpass", "-p", pw, "scp", *scp_opts, f"root@{host}:{remote}", str(local)],
        check=True,
        timeout=timeout,
    )

def scp_put(host: str, pw: str, opts: list[str], local: Path, remote: str, timeout: int = 60) -> None:
    scp_opts = [o if o != "-p" else "-P" for o in opts]
    subprocess.run(
        ["sshpass", "-p", pw, "scp", *scp_opts, str(local), f"root@{host}:{remote}"],
        check=True,
        timeout=timeout,
    )

def detect_board_from_text(txt: str) -> str:
    low = txt.lower()
    if "n71map" in low or "s8003" in low or "j71t" in low:
        return "n71map"
    if "n71ap" in low or "s8000" in low or "j71s" in low:
        return "n71ap"
    return ""

def detect_device_info(host: str, pw: str, opts: list[str]) -> tuple[str, str]:
    r = ssh_run(
        host,
        pw,
        opts,
        'export PATH="/var/jb/usr/bin:/var/jb/bin:/usr/sbin:/usr/bin:/bin:/sbin:$PATH"; '
        "cat /private/preboot/active 2>/dev/null; echo ''; echo '---BOARD---'; "
        "ioreg -p IODeviceTree -d 2 -l 2>/dev/null | grep -iE '(target-sub-type|compatible|model|target-type)' | head -n 25",
        timeout=20,
    )
    if r.returncode != 0:
        raise RuntimeError(f"Failed to query connected device: {r.stderr.strip()}")
    parts = r.stdout.split("---BOARD---", 1)
    uuid_raw = parts[0].strip().upper()
    if not re.fullmatch(r"[0-9A-F]{40}", uuid_raw):
        raise RuntimeError(f"Invalid or missing /private/preboot/active UUID: {uuid_raw!r}")
    board_txt = parts[1] if len(parts) > 1 else ""
    board = detect_board_from_text(board_txt)
    if not board and shutil.which("ideviceinfo"):
        try:
            hw = subprocess.check_output(
                ["ideviceinfo", "-k", "HardwareModel"],
                text=True,
                stderr=subprocess.DEVNULL,
                timeout=4.0,
            ).strip()
            board = detect_board_from_text(hw)
        except Exception:
            pass
    if not board:
        raise RuntimeError(f"Could not identify iPhone 6s board (N71mAP/N71AP) from IODeviceTree:\n{board_txt}")
    return uuid_raw, board

def pack_with_ticket(im4p_bytes: bytes, orig_img4_bytes: bytes, expected_fourcc: str) -> bytes:
    orig = pyimg4.IMG4(orig_img4_bytes)
    if not orig.im4m:
        raise RuntimeError(f"Original Preboot {expected_fourcc} IMG4 has no IM4M ticket")
    new_im4p = pyimg4.IM4P(im4p_bytes)
    if new_im4p.fourcc != expected_fourcc:
        raise RuntimeError(f"Expected {expected_fourcc} IM4P, got {new_im4p.fourcc}")
    packed = pyimg4.IMG4(im4p=new_im4p, im4m=orig.im4m).output()
    chk = pyimg4.IMG4(packed)
    if chk.im4m.output() != orig.im4m.output():
        raise RuntimeError(f"IM4M ticket verification failed for {expected_fourcc}")
    if chk.im4p.fourcc != expected_fourcc:
        raise RuntimeError(f"IMG4 round-trip fourcc mismatch for {expected_fourcc}")
    return packed

def sync_device_clock(host: str, pw: str, opts: list[str]) -> str:
    now_epoch = int(time.time())
    utc_iso = time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(now_epoch))
    utc_bsd = time.strftime("%m%d%H%M%Y.%S", time.gmtime(now_epoch))
    cmd = f"""
    rm -f /var/db/timed/com.apple.timed.plist
    if [ -x /var/jb/usr/bin/date ]; then
      /var/jb/usr/bin/date -u -s "{utc_iso}" >/dev/null 2>&1 || /var/jb/usr/bin/date -u "{utc_bsd}" >/dev/null 2>&1 || true
    else
      date -u "{utc_bsd}" >/dev/null 2>&1 || true
    fi
    echo "{now_epoch}" > /var/db/n71m_last_clock
    /var/jb/usr/bin/killall -9 timed 2>/dev/null || killall -9 timed 2>/dev/null || true
    sync
    /var/jb/usr/bin/date 2>/dev/null || date 2>/dev/null || true
    """
    r = ssh_run(host, pw, opts, cmd, timeout=20)
    return r.stdout.strip().splitlines()[-1] if r.stdout.strip() else ""

def restore_preboot(host: str, pw: str, opts: list[str], backup_root: Path) -> None:
    uuid, board = detect_device_info(host, pw, opts)
    kc_dst = f"/private/preboot/{uuid}/System/Library/Caches/com.apple.kernelcaches/kernelcache"
    dt_dst = f"/private/preboot/{uuid}/usr/standalone/firmware/devicetree.img4"
    print(f"[*] Detected device board={board}, Preboot UUID={uuid}")

    r = ssh_run(
        host,
        pw,
        opts,
        f"""
        set -e
        if [ -f /var/root/preboot_bak_pmu/kernelcache.orig ] && [ -f /var/root/preboot_bak_pmu/devicetree.orig ]; then
          cp -f /var/root/preboot_bak_pmu/kernelcache.orig {kc_dst}.rest
          cp -f /var/root/preboot_bak_pmu/devicetree.orig {dt_dst}.rest
          chmod 644 {kc_dst}.rest {dt_dst}.rest
          chown 0:0 {kc_dst}.rest {dt_dst}.rest
          mv -f {kc_dst}.rest {kc_dst}
          mv -f {dt_dst}.rest {dt_dst}
          sync
          echo "RESTORED_FROM_DEVICE"
        else
          echo "NO_DEVICE_BACKUP"
        fi
        """,
        timeout=30,
    )
    if r.returncode != 0:
        raise RuntimeError(f"Restore failed on device: {r.stderr.strip()}")
    if "RESTORED_FROM_DEVICE" in r.stdout:
        print("[+] Restored original Preboot kernelcache & devicetree from /var/root/preboot_bak_pmu/.")
        print("    Power off the phone, enter DFU mode, and run: yigitzra1n boot")
        return

    mac_bak = backup_root / f"pmu_{uuid}"
    kc_bak = mac_bak / "kernelcache.orig.img4"
    dt_bak = mac_bak / "devicetree.orig.img4"
    if not (kc_bak.is_file() and dt_bak.is_file()):
        raise RuntimeError(
            f"No PMU backup found on device (/var/root/preboot_bak_pmu) or Mac ({mac_bak})."
        )
    kc_sha = sha256_bytes(kc_bak.read_bytes())
    dt_sha = sha256_bytes(dt_bak.read_bytes())
    scp_put(host, pw, opts, kc_bak, f"{kc_dst}.rest")
    scp_put(host, pw, opts, dt_bak, f"{dt_dst}.rest")
    r2 = ssh_run(
        host,
        pw,
        opts,
        f"""
        set -e
        SHA_BIN=$(command -v sha256sum 2>/dev/null || echo /var/jb/usr/bin/sha256sum)
        KL=$("$SHA_BIN" {kc_dst}.rest); DL=$("$SHA_BIN" {dt_dst}.rest)
        [ "${{KL%% *}}" = "{kc_sha}" ] && [ "${{DL%% *}}" = "{dt_sha}" ]
        chmod 644 {kc_dst}.rest {dt_dst}.rest
        chown 0:0 {kc_dst}.rest {dt_dst}.rest
        mv -f {kc_dst}.rest {kc_dst}
        mv -f {dt_dst}.rest {dt_dst}
        sync
        """,
        timeout=30,
    )
    if r2.returncode != 0:
        raise RuntimeError(f"Mac backup restore verification failed: {r2.stderr.strip()}")
    print(f"[+] Restored original Preboot kernelcache & devicetree from Mac backup ({mac_bak}).")

def apply_thermal_relief_ssh(host: str, pw: str, opts: list[str]) -> bool:
    ssh_run(host, pw, opts, "mount -uw / 2>/dev/null || true; mkdir -p /usr/local/share/backups", timeout=20)
    patched_any = False
    for board in ("N71mAP", "N71AP"):
        p = f"/System/Library/ThermalMonitor/{board}-Info.plist"
        bak = f"/usr/local/share/backups/{board}-Info.plist.orig"
        r_chk = ssh_run(host, pw, opts, f'[ -f "{p}" ]', timeout=15)
        if r_chk.returncode != 0:
            continue
        ssh_run(host, pw, opts, f'[ -f "{bak}" ] || cp -p "{p}" "{bak}"', timeout=15)
        r_b64 = ssh_run(host, pw, opts, f'base64 < "{bak}" | tr -d "\\n"', timeout=20)
        if r_b64.returncode != 0 or not r_b64.stdout.strip():
            continue
        patched = patch_thermal_bytes(base64.b64decode(r_b64.stdout.strip()))
        with tempfile.TemporaryDirectory(prefix="yg_tm_") as td:
            loc = Path(td) / f"{board}-Info.plist"
            loc.write_bytes(patched)
            scp_put(host, pw, opts, loc, f"{p}.new")
        r_mv = ssh_run(host, pw, opts, f'chmod 644 "{p}.new" && chown 0:0 "{p}.new" && mv -f "{p}.new" "{p}"', timeout=20)
        if r_mv.returncode == 0:
            patched_any = True
    if patched_any:
        ssh_run(host, pw, opts, "killall -9 thermalmonitord 2>/dev/null || true", timeout=15)
    return patched_any

def restore_thermal_ssh(host: str, pw: str, opts: list[str]) -> bool:
    ssh_run(host, pw, opts, "mount -uw / 2>/dev/null || true", timeout=20)
    restored = False
    for board in ("N71mAP", "N71AP"):
        p = f"/System/Library/ThermalMonitor/{board}-Info.plist"
        bak = f"/usr/local/share/backups/{board}-Info.plist.orig"
        r = ssh_run(
            host,
            pw,
            opts,
            f'if [ -f "{bak}" ]; then cp -p "{bak}" "{p}.rest" && chmod 644 "{p}.rest" && chown 0:0 "{p}.rest" && mv -f "{p}.rest" "{p}" && echo RESTORED; fi',
            timeout=20,
        )
        if "RESTORED" in r.stdout:
            restored = True
    if restored:
        ssh_run(host, pw, opts, "killall -9 thermalmonitord 2>/dev/null || true", timeout=15)
    return restored

def repair_dpkg_status_text(raw: str) -> tuple[str, bool]:
    norm = raw.replace("\r\n", "\n")
    out_lines: list[str] = []
    prev_nonempty = False
    changed = norm != raw
    for ln in norm.split("\n"):
        if prev_nonempty and ln.startswith("Package:"):
            out_lines.append("")
            changed = True
        out_lines.append(ln)
        prev_nonempty = bool(ln)
    res = "\n".join(out_lines)
    if res:
        if not res.endswith("\n"):
            res += "\n\n"
            changed = True
        elif not res.endswith("\n\n"):
            res += "\n"
            changed = True
    return res, changed

def deploy_sshd_launcher_ssh(host: str, pw: str, opts: list[str], launcher_path: Path) -> bool:
    if not launcher_path.is_file():
        return False
    ssh_run(host, pw, opts, "mount -uw / 2>/dev/null || true; mkdir -p /usr/local/libexec", timeout=20)
    scp_put(host, pw, opts, launcher_path, "/usr/local/libexec/ios16_sshd_launcher.new")
    r = ssh_run(
        host,
        pw,
        opts,
        "chmod 755 /usr/local/libexec/ios16_sshd_launcher.new && "
        "chown 0:0 /usr/local/libexec/ios16_sshd_launcher.new && "
        "mv -f /usr/local/libexec/ios16_sshd_launcher.new /usr/local/libexec/ios16_sshd_launcher && "
        "/usr/local/libexec/ios16_sshd_launcher --gmr-daemon",
        timeout=25,
    )
    return r.returncode == 0

def _has_installed_pkg_or_provide(status_text: str, pkg_name: str, provide_name: str) -> bool:
    for blk in status_text.split("\n\n"):
        if not blk.strip():
            continue
        pkg = ""
        installed = False
        provides = ""
        for ln in blk.splitlines():
            if ln.startswith("Package:"):
                pkg = ln.split(":", 1)[1].strip()
            elif ln.startswith("Status:"):
                installed = "install ok installed" in ln
            elif ln.startswith("Provides:"):
                provides = ln.split(":", 1)[1]
        if not installed:
            continue
        if pkg == pkg_name:
            return True
        if provide_name and any(p.strip().split(" ", 1)[0] == provide_name for p in provides.split(",")):
            return True
    return False

def _find_or_fetch_libkrw0_tfp0(root_dir: Path, skip_download: bool) -> Path | None:
    cache_dir = root_dir / ".cache/procursus"
    debs_dir = cache_dir / "debs"
    existing = sorted(debs_dir.glob("libkrw0-tfp0_*.deb")) if debs_dir.is_dir() else []
    if existing:
        return existing[-1]
    if skip_download:
        return None
    resolver = root_dir / "scripts/resolve_procursus_debs.py"
    if not resolver.is_file():
        return None
    r = subprocess.run(
        [sys.executable, str(resolver), "--cache-dir", str(cache_dir), "--packages", "libkrw0-tfp0"],
        capture_output=True,
        text=True,
        timeout=120,
    )
    if r.returncode != 0:
        return None
    existing = sorted(debs_dir.glob("libkrw0-tfp0_*.deb")) if debs_dir.is_dir() else []
    return existing[-1] if existing else None

def repair_sileo_dpkg_ssh(
    host: str, pw: str, opts: list[str], root_dir: Path, skip_download: bool = False
) -> list[str]:
    notes: list[str] = []
    status_remote = "/var/jb/Library/dpkg/status"
    r_chk = ssh_run(host, pw, opts, f'[ -f "{status_remote}" ]', timeout=15)
    if r_chk.returncode != 0:
        notes.append("Procursus dpkg status not found yet (skipped)")
        return notes

    with tempfile.TemporaryDirectory(prefix="yg_dpkg_") as td:
        local_st = Path(td) / "status"
        scp_get(host, pw, opts, status_remote, local_st)
        raw = local_st.read_text(encoding="utf-8", errors="replace")
        fixed, changed = repair_dpkg_status_text(raw)
        if changed:
            fixed_p = Path(td) / "status.ygfix"
            fixed_p.write_text(fixed, encoding="utf-8")
            scp_put(host, pw, opts, fixed_p, f"{status_remote}.ygfix")
            r_mv = ssh_run(
                host,
                pw,
                opts,
                f'chmod 644 "{status_remote}.ygfix" && chown 0:0 "{status_remote}.ygfix" && mv -f "{status_remote}.ygfix" "{status_remote}" && sync',
                timeout=20,
            )
            if r_mv.returncode == 0:
                notes.append("Repaired /var/jb/Library/dpkg/status (split glued Package: stanza / fixed EOF newline)")
            raw = fixed

        if not _has_installed_pkg_or_provide(raw, "libkrw0-tfp0", "libkrw0-plugin"):
            deb = _find_or_fetch_libkrw0_tfp0(root_dir, skip_download)
            if deb is not None and deb.is_file():
                scp_put(host, pw, opts, deb, "/tmp/libkrw0-tfp0.deb")
                r_ins = ssh_run(
                    host,
                    pw,
                    opts,
                    'export PATH="/var/jb/usr/local/sbin:/var/jb/usr/local/bin:/var/jb/usr/sbin:/var/jb/usr/bin:/var/jb/sbin:/var/jb/bin:$PATH"; '
                    "dpkg -i /tmp/libkrw0-tfp0.deb && rm -f /tmp/libkrw0-tfp0.deb",
                    timeout=45,
                )
                if r_ins.returncode == 0:
                    notes.append(f"Installed {deb.name} (provides libkrw0-plugin for Sileo)")
                else:
                    ssh_run(host, pw, opts, "rm -f /tmp/libkrw0-tfp0.deb", timeout=10)
                    notes.append(f"dpkg -i libkrw0-tfp0 returned rc={r_ins.returncode}")
            else:
                r_apt = ssh_run(
                    host,
                    pw,
                    opts,
                    'export PATH="/var/jb/usr/local/sbin:/var/jb/usr/local/bin:/var/jb/usr/sbin:/var/jb/usr/bin:/var/jb/sbin:/var/jb/bin:$PATH"; '
                    'apt-get -o Dpkg::Options::="--force-confdef" --fix-broken install -y',
                    timeout=90,
                )
                if r_apt.returncode == 0:
                    notes.append("Fixed broken Sileo dependencies via apt-get --fix-broken install")
        else:
            notes.append("libkrw0-plugin already satisfied")

    r_aud = ssh_run(
        host,
        pw,
        opts,
        'export PATH="/var/jb/usr/local/sbin:/var/jb/usr/local/bin:/var/jb/usr/sbin:/var/jb/usr/bin:/var/jb/sbin:/var/jb/bin:$PATH"; '
        "dpkg --audit",
        timeout=30,
    )
    if r_aud.returncode == 0 and not r_aud.stdout.strip():
        notes.append("dpkg --audit clean")
    else:
        ssh_run(
            host,
            pw,
            opts,
            'export PATH="/var/jb/usr/local/sbin:/var/jb/usr/local/bin:/var/jb/usr/sbin:/var/jb/usr/bin:/var/jb/sbin:/var/jb/bin:$PATH"; '
            "dpkg --configure -a",
            timeout=60,
        )
        r_aud2 = ssh_run(
            host,
            pw,
            opts,
            'export PATH="/var/jb/usr/local/sbin:/var/jb/usr/local/bin:/var/jb/usr/sbin:/var/jb/usr/bin:/var/jb/sbin:/var/jb/bin:$PATH"; '
            "dpkg --audit",
            timeout=30,
        )
        if r_aud2.returncode == 0 and not r_aud2.stdout.strip():
            notes.append("dpkg --configure -a & dpkg --audit clean")
        else:
            notes.append("dpkg --audit still reported pending items")
    return notes

def apply_pmu_patch(args: argparse.Namespace) -> None:
    root_dir = Path(args.root_dir)
    backup_root = root_dir / "build/backups"
    launcher_path = Path(args.launcher) if args.launcher else (root_dir / "build/bin/ios16_sshd_launcher")
    if args.restore:
        print("[1/2] Connecting to booted iOS 16 device over USB SSH...")
        with usb_ssh.open_usb_ssh(host=args.host, explicit_port=args.port, wait_tries=25) as (host, port, pw, opts):
            print("[2/2] Restoring original Preboot kernelcache, DeviceTree & ThermalMonitor plists...")
            restore_preboot(host, pw, opts, backup_root)
            if restore_thermal_ssh(host, pw, opts):
                print("  [+] Restored original ThermalMonitor plists.")
        return

    kc_im4p_path = Path(args.kc_im4p)
    dt_map = {
        "n71map": Path(args.dt_n71map),
        "n71ap": Path(args.dt_n71ap),
    }

    print("[1/6] Verifying local AppleD2255PMU + Site5 kernelcache...")
    kc_im4p_bytes, kc_dec_sha = verify_v22_kernel_im4p(kc_im4p_path)
    print(f"  [+] Kernelcache OK ({len(kc_im4p_bytes)} B, dec_sha256={kc_dec_sha[:16]})")

    print("[2/6] Connecting to booted iOS 16 device over USB SSH...")
    with usb_ssh.open_usb_ssh(host=args.host, explicit_port=args.port, wait_tries=25) as (host, port, pw, opts):

        uuid, board = detect_device_info(host, pw, opts)
        dt_im4p_path = dt_map[board]
        if not dt_im4p_path.is_file():
            raise RuntimeError(f"Missing DeviceTree for {board}: {dt_im4p_path}")
        dt_im4p_bytes, dt_dec_sha = verify_v22_dt_im4p(dt_im4p_path)
        print(f"  [+] Connected: board={board}, Preboot UUID={uuid}")
        print(f"  [+] DeviceTree ({board}) OK ({len(dt_im4p_bytes)} B, dec_sha256={dt_dec_sha[:16]})")

        kc_dst = f"/private/preboot/{uuid}/System/Library/Caches/com.apple.kernelcaches/kernelcache"
        dt_dst = f"/private/preboot/{uuid}/usr/standalone/firmware/devicetree.img4"
        preboot_updated = False
        mac_bak = backup_root / f"pmu_{uuid}"

        with tempfile.TemporaryDirectory(prefix="yg_pmu_") as td_s:
            td = Path(td_s)
            orig_kc_p = td / "kc_orig.img4"
            orig_dt_p = td / "dt_orig.img4"

            print("[3/6] Pulling current Preboot IMG4s to preserve device IM4M tickets & backups...")
            scp_get(host, pw, opts, kc_dst, orig_kc_p)
            scp_get(host, pw, opts, dt_dst, orig_dt_p)
            orig_kc_bytes = orig_kc_p.read_bytes()
            orig_dt_bytes = orig_dt_p.read_bytes()

            mac_bak.mkdir(parents=True, exist_ok=True)
            if not (mac_bak / "kernelcache.orig.img4").exists():
                (mac_bak / "kernelcache.orig.img4").write_bytes(orig_kc_bytes)
            if not (mac_bak / "devicetree.orig.img4").exists():
                (mac_bak / "devicetree.orig.img4").write_bytes(orig_dt_bytes)

            r_bak = ssh_run(
                host,
                pw,
                opts,
                f"""
                set -e
                mkdir -p /var/root/preboot_bak_pmu
                [ -f /var/root/preboot_bak_pmu/kernelcache.orig ] || cp -p {kc_dst} /var/root/preboot_bak_pmu/kernelcache.orig
                [ -f /var/root/preboot_bak_pmu/devicetree.orig ] || cp -p {dt_dst} /var/root/preboot_bak_pmu/devicetree.orig
                sync
                """,
                timeout=30,
            )
            if r_bak.returncode != 0:
                raise RuntimeError(f"Failed to back up Preboot on device: {r_bak.stderr.strip()}")

            print("[4/6] Checking & installing Preboot kernelcache + DeviceTree...")
            new_kc_bytes = pack_with_ticket(kc_im4p_bytes, orig_kc_bytes, "krnl")
            new_dt_bytes = pack_with_ticket(dt_im4p_bytes, orig_dt_bytes, "dtre")
            new_kc_sha = sha256_bytes(new_kc_bytes)
            new_dt_sha = sha256_bytes(new_dt_bytes)
            orig_kc_sha = sha256_bytes(orig_kc_bytes)
            orig_dt_sha = sha256_bytes(orig_dt_bytes)

            if new_kc_sha == orig_kc_sha and new_dt_sha == orig_dt_sha:
                print(f"  [=] Preboot kernelcache ({new_kc_sha[:16]}) & DeviceTree ({new_dt_sha[:16]}) already up to date.")
            else:
                new_kc_p = td / "kc_new.img4"
                new_dt_p = td / "dt_new.img4"
                new_kc_p.write_bytes(new_kc_bytes)
                new_dt_p.write_bytes(new_dt_bytes)

                scp_put(host, pw, opts, new_kc_p, f"{kc_dst}.new")
                scp_put(host, pw, opts, new_dt_p, f"{dt_dst}.new")

                install_cmd = f"""
                set -e
                SHA_BIN=""
                if [ -x /var/jb/usr/bin/sha256sum ]; then
                  SHA_BIN="/var/jb/usr/bin/sha256sum"
                elif command -v sha256sum >/dev/null 2>&1; then
                  SHA_BIN="$(command -v sha256sum)"
                else
                  echo "MISSING_SHA256SUM" >&2
                  rm -f {kc_dst}.new {dt_dst}.new
                  exit 1
                fi
                KL=$("$SHA_BIN" {kc_dst}.new)
                DL=$("$SHA_BIN" {dt_dst}.new)
                KG="${{KL%% *}}"
                DG="${{DL%% *}}"
                if [ "$KG" != "{new_kc_sha}" ] || [ "$DG" != "{new_dt_sha}" ]; then
                  echo "SHA_MISMATCH kc=$KG dt=$DG" >&2
                  rm -f {kc_dst}.new {dt_dst}.new
                  exit 1
                fi
                chmod 644 {kc_dst}.new {dt_dst}.new
                chown 0:0 {kc_dst}.new {dt_dst}.new
                mv -f {kc_dst}.new {kc_dst}
                mv -f {dt_dst}.new {dt_dst}
                FLK=$("$SHA_BIN" {kc_dst})
                FLD=$("$SHA_BIN" {dt_dst})
                echo "FINAL_KC=${{FLK%% *}}"
                echo "FINAL_DT=${{FLD%% *}}"
                sync
                """
                r_inst = ssh_run(host, pw, opts, install_cmd, timeout=45)
                if r_inst.returncode != 0:
                    raise RuntimeError(f"Preboot atomic install failed:\n{r_inst.stderr.strip()}")
                if f"FINAL_KC={new_kc_sha}" not in r_inst.stdout or f"FINAL_DT={new_dt_sha}" not in r_inst.stdout:
                    raise RuntimeError(f"Final SHA verification mismatch:\n{r_inst.stdout}")
                preboot_updated = True
                print(f"  [+] Installed & verified kernelcache ({new_kc_sha[:16]}) and DeviceTree ({new_dt_sha[:16]})")

        print("[5/6] Applying ThermalMonitor relief & updating ios16_sshd_launcher...")
        if apply_thermal_relief_ssh(host, pw, opts):
            print("  [+] Applied ThermalMonitor throttling relief (backups in /usr/local/share/backups/)")
        if deploy_sshd_launcher_ssh(host, pw, opts, launcher_path):
            print("  [+] Updated /usr/local/libexec/ios16_sshd_launcher (gmr v7 + dpkg self-heal)")

        print("[6/6] Repairing Sileo / Procursus dpkg database & syncing clock...")
        for note in repair_sileo_dpkg_ssh(host, pw, opts, root_dir, skip_download=args.skip_download):
            print(f"  [+] {note}")
        dev_date = sync_device_clock(host, pw, opts)
        print(f"  [+] Reset timed RTC cache & synced clock ({dev_date})")
        print(f"  [+] Preboot backups preserved on device (/var/root/preboot_bak_pmu/) and Mac ({mac_bak})")
        print("")
        if preboot_updated:
            print("[+] All device patches applied! Power off your iPhone 6s, enter DFU mode, and run:")
            print("      yigitzra1n boot")
        else:
            print("[+] All device patches verified/applied (Preboot was already up to date — no reboot required).")
        print("    To install or update yigitzra1n.app separately, run:")
        print("      yigitzra1n install-app")

def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root-dir", default=str(SCRIPT_DIR.parent))
    ap.add_argument("--kc-im4p", default="")
    ap.add_argument("--dt-n71map", default="")
    ap.add_argument("--dt-n71ap", default="")
    ap.add_argument("--launcher", default="")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=0)
    ap.add_argument("--restore", action="store_true")
    ap.add_argument("--skip-download", action="store_true")
    ap.add_argument("--check-local", action="store_true")
    args = ap.parse_args()

    root = Path(args.root_dir)
    if not args.kc_im4p:
        args.kc_im4p = str(root / "build/kernelcache.release.n71.im4p")
    if not args.dt_n71map:
        args.dt_n71map = str(root / "build/DeviceTree.n71map.im4p")
    if not args.dt_n71ap:
        args.dt_n71ap = str(root / "build/DeviceTree.n71ap.im4p")

    if args.check_local:
        try:
            verify_v22_kernel_im4p(Path(args.kc_im4p))
            verify_v22_dt_im4p(Path(args.dt_n71map))
            verify_v22_dt_im4p(Path(args.dt_n71ap))
            sys.exit(0)
        except Exception as exc:
            print(f"[*] Local PMU artifacts need rebuild: {exc}")
            sys.exit(1)

    apply_pmu_patch(args)

if __name__ == "__main__":
    main()
