#!/usr/bin/env python3
import argparse
import subprocess
import tempfile
from pathlib import Path

PATCH_OFFSET = 0x0A034
ORIG_BYTES = bytes.fromhex("40010034")
REPL_BYTES = bytes.fromhex("1f2003d5")
ANCHOR_ORIG = bytes.fromhex("fa0700944001003414f6ff97")
ANCHOR_REPL = bytes.fromhex("fa0700941f2003d514f6ff97")

def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--in", dest="inp", required=True, help="Input stock watchdogd binary")
    ap.add_argument("--out", dest="out", required=True, help="Output patched watchdogd binary")
    args = ap.parse_args()

    inp = Path(args.inp)
    out = Path(args.out)

    ent_xml = subprocess.check_output(
        ["codesign", "-d", "--entitlements", "-", "--xml", str(inp)],
        stderr=subprocess.DEVNULL,
    )

    buf = bytearray(inp.read_bytes())
    cur = bytes(buf[PATCH_OFFSET : PATCH_OFFSET + len(ORIG_BYTES)])
    if cur == REPL_BYTES:
        pass
    elif cur == ORIG_BYTES:
        buf[PATCH_OFFSET : PATCH_OFFSET + len(REPL_BYTES)] = REPL_BYTES
    else:
        pos = buf.find(ANCHOR_ORIG)
        if pos >= 0:
            buf[pos + 4 : pos + 4 + len(REPL_BYTES)] = REPL_BYTES
        elif buf.find(ANCHOR_REPL) < 0:
            raise RuntimeError(
                f"Unexpected bytes in watchdogd @ 0x{PATCH_OFFSET:x}: got={cur.hex()} expected={ORIG_BYTES.hex()}"
            )

    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(buf)

    sign_cmd = ["codesign", "-f", "-s", "-", "-i", "com.apple.watchdogd"]
    ent_path = None
    try:
        if ent_xml.strip():
            with tempfile.NamedTemporaryFile(suffix=".ent.plist", delete=False) as tf:
                tf.write(ent_xml)
                ent_path = Path(tf.name)
            sign_cmd.extend(["--entitlements", str(ent_path)])
        sign_cmd.append(str(out))
        subprocess.run(sign_cmd, check=True, capture_output=True)
    finally:
        if ent_path is not None:
            ent_path.unlink(missing_ok=True)

    print(f"[+] Patched and signed watchdogd -> {out} ({out.stat().st_size} B)")

if __name__ == "__main__":
    main()
