#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
OUT_BIN="${1:-$ROOT_DIR/yigitzra1n-gui}"
CC_BIN="${CC:-$(command -v clang || command -v gcc)}"

"$CC_BIN" -O2 -Wall -Wextra "$ROOT_DIR/gui/linux/main.c" -ldl -o "$OUT_BIN"
strip "$OUT_BIN" 2>/dev/null || true
chmod 755 "$OUT_BIN"

echo "[+] Built Linux yigitzra1n-gui -> $OUT_BIN"
ls -lh "$OUT_BIN"
