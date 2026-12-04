#!/usr/bin/env python3
from __future__ import annotations
import argparse
import os
import plistlib
import shutil
from pathlib import Path

def patch_thermal_bytes(raw_bytes: bytes) -> bytes:
    pl = plistlib.loads(raw_bytes)

    bl = pl.get("backlightComponentControl")
    if isinstance(bl, dict) and isinstance(bl.get("BacklightBrightness"), list):
        for item in bl["BacklightBrightness"]:
            if isinstance(item, dict):
                item["level"] = 100

    cpu = pl.get("cpuComponentControl")
    if isinstance(cpu, dict):
        cpu["minReachableLoadIndex"] = 100

    gpc = pl.get("generalProductConfig")
    if isinstance(gpc, dict):
        gpc["canForceThermalLevels"] = False
        gpc["needsContextualClamp"] = False

    tml = pl.get("thermalMitigationLimits")
    if isinstance(tml, dict):
        for d in tml.values():
            if isinstance(d, dict):
                for k in list(d.keys()):
                    d[k] = 100 if k == "dtThermalLevel" else 101

    hotspots = pl.get("hotspots")
    if isinstance(hotspots, list):
        for h in hotspots:
            if not isinstance(h, dict):
                continue
            if h.get("description") == "DieTempHS":
                h["target"] = 95
            else:
                h["target"] = 78
                if "ForcedThermalLevelTarget0" in h:
                    h["ForcedThermalLevelTarget0"] = 82
                if "ForcedThermalLevelTarget1" in h:
                    h["ForcedThermalLevelTarget1"] = 86
                if "ForcedThermalPressureLevelLightTarget" in h:
                    h["ForcedThermalPressureLevelLightTarget"] = 78
                if "THERMAL_TRAP_LOAD" in h:
                    h["THERMAL_TRAP_LOAD"] = 88
                if "THERMAL_TRAP_SLEEP" in h:
                    h["THERMAL_TRAP_SLEEP"] = 92

    dtt = pl.get("DecisionTreeTable")
    if isinstance(dtt, dict):
        for tbl in dtt.values():
            if not isinstance(tbl, dict):
                continue
            for key in ("dtCPU", "dtGPU", "dtBacklight", "dtCharger", "dtRadio"):
                val = tbl.get(key)
                if isinstance(val, list):
                    tbl[key] = [101] * len(val)
                elif isinstance(val, dict) and isinstance(val.get("maxLIs"), list):
                    val["maxLIs"] = [101] * len(val["maxLIs"])
            tl = tbl.get("dtThermalLevel")
            if isinstance(tl, dict) and isinstance(tl.get("maxLIs"), list):
                tl["maxLIs"] = [100] * len(tl["maxLIs"])

    return plistlib.dumps(pl, fmt=plistlib.FMT_BINARY)

def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("target", help="Path to ThermalMonitor *-Info.plist")
    ap.add_argument("--backup", default="", help="Optional backup path for original plist")
    ap.add_argument("--out", default="", help="Optional output path (defaults to in-place)")
    args = ap.parse_args()

    src = Path(args.target)
    if not src.is_file():
        raise SystemExit(f"Error: plist not found: {src}")

    if args.backup:
        bak = Path(args.backup)
        if not bak.is_file():
            bak.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, bak)

    patched = patch_thermal_bytes(src.read_bytes())
    dst = Path(args.out) if args.out else src
    tmp = dst.with_name(dst.name + ".ygtmp")
    tmp.write_bytes(patched)
    os.chmod(tmp, 0o644)
    tmp.replace(dst)
    print(f"[+] Patched ThermalMonitor plist: {dst} ({len(patched)} B)")

if __name__ == "__main__":
    main()
