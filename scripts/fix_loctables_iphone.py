#!/usr/bin/env python3
from __future__ import annotations

import os
import pathlib
import plistlib
import shutil
import sys

EXPLICIT_IP8_COPIES = (
    "System/Library/PrivateFrameworks/SettingsCellularUI.framework/Aries.loctable",
    "System/Library/PrivateFrameworks/SettingsCellularUI.framework/VONR-D63.loctable",
    "System/Library/PrivateFrameworks/SettingsCellularUI.framework/Assets.car",
    "System/Library/PreferenceBundles/CarrierSettings.bundle/Carrier.loctable",
    "System/Library/PrivateFrameworks/SIMSetupSupport.framework/Localizable.loctable",
    "Applications/SIMSetupUIService.app/Localizable.loctable",
    "System/Library/LocationBundles/Oos.bundle/InfoPlist.loctable",
    "System/Library/LocationBundles/WifiCalling.bundle/InfoPlist.loctable",
    "System/Library/LocationBundles/Wea.bundle/InfoPlist.loctable",
    "System/Library/PreferenceBundles/AirPortSettings.bundle/AirPort.loctable",
    "System/Library/PreferenceBundles/VPNPreferences.bundle/MobileVPN.loctable",
    "System/Library/PreferenceBundles/KeyboardSettings.bundle/Keyboard.loctable",
    "System/Library/PreferenceBundles/KeyboardSettings.bundle/Preferences_hwr.loctable",
    "System/Library/PreferenceBundles/AccountSettings/DAVSettings.bundle/DAVAdvancedSetup.loctable",
    "System/Library/PreferenceBundles/AccountSettings/LDAPSettings.bundle/LDAPAccountSetup.loctable",
    "System/Library/PrivateFrameworks/WirelessDiagnostics.framework/InfoPlist.loctable",
    "System/Library/PrivateFrameworks/PreferencesUI.framework/Assets.car",
    "System/Library/PrivateFrameworks/Preferences.framework/Assets.car",
    "System/Library/PrivateFrameworks/TelephonyUI.framework/Assets.car",
    "System/Library/PreferenceBundles/CallingLineIdRestrictionTelephonySettings.bundle/CallingLineIdRestriction.loctable",
    "System/Library/PrivateFrameworks/TelephonyPreferences.framework/SubscriptionLabel.loctable",
)

MERGE_WITH_IPAD_FALLBACK = (
    "System/Library/PrivateFrameworks/SettingsCellularUI.framework/Cellular.loctable",
)

def _load_plist(path: pathlib.Path):
    try:
        with path.open("rb") as f:
            data = plistlib.load(f)
        return data if isinstance(data, dict) else None
    except Exception:
        return None

def _save_binary_plist(path: pathlib.Path, data: dict) -> None:
    tmp = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    with tmp.open("wb") as f:
        plistlib.dump(data, f, fmt=plistlib.FMT_BINARY)
    os.chmod(tmp, 0o644)
    try:
        os.chown(tmp, 0, 0)
    except PermissionError:
        pass
    tmp.replace(path)

def _ensure_iphone_and_plain_keys(data: dict) -> tuple[dict, bool]:
    changed = False
    out = dict(data)
    non_meta = [k for k in data.keys() if isinstance(k, str) and not k.startswith("LocProvenance")]
    has_iphone = any(k.endswith("~iphone") for k in non_meta)
    has_plain = any("~" not in k for k in non_meta)

    if has_iphone:
        for k, v in list(out.items()):
            if isinstance(k, str) and k.endswith("~iphone") and isinstance(v, dict):
                base = k[: -len("~iphone")]
                if base and base not in out:
                    out[base] = dict(v)
                    changed = True
    elif not has_plain:
        for k, v in list(out.items()):
            if isinstance(k, str) and k.endswith("~ipad") and isinstance(v, dict):
                base = k[: -len("~ipad")]
                if not base:
                    continue
                iphone_k = f"{base}~iphone"
                if iphone_k not in out:
                    out[iphone_k] = dict(v)
                    changed = True
                if base not in out:
                    out[base] = dict(v)
                    changed = True
    return out, changed

def _merge_ip8_over_ipad_loctable(ip8_path: pathlib.Path, r16_path: pathlib.Path) -> bool:
    ip8_data = _load_plist(ip8_path)
    if ip8_data is None:
        return False
    r16_data = _load_plist(r16_path) if r16_path.exists() else {}
    if r16_data is None:
        r16_data = {}

    merged = dict(ip8_data)
    ipad_fallbacks: dict[str, dict] = {}
    for k, v in r16_data.items():
        if isinstance(k, str) and isinstance(v, dict) and not k.startswith("LocProvenance"):
            base = k.split("~", 1)[0]
            if base:
                bucket = ipad_fallbacks.setdefault(base, {})
                for sk, sv in v.items():
                    bucket.setdefault(sk, sv)

    for k, v in list(merged.items()):
        if isinstance(k, str) and isinstance(v, dict) and not k.startswith("LocProvenance"):
            base = k.split("~", 1)[0]
            fb = ipad_fallbacks.get(base)
            if fb:
                upd = dict(v)
                for sk, sv in fb.items():
                    if sk not in upd:
                        upd[sk] = sv
                merged[k] = upd

    merged, _ = _ensure_iphone_and_plain_keys(merged)
    _save_binary_plist(r16_path, merged)
    return True

def _copy_ip8_file(ip8_path: pathlib.Path, r16_path: pathlib.Path) -> bool:
    if not ip8_path.is_file() or not r16_path.parent.is_dir():
        return False
    shutil.copy2(ip8_path, r16_path)
    os.chmod(r16_path, 0o644)
    try:
        os.chown(r16_path, 0, 0)
    except PermissionError:
        pass
    if r16_path.suffix == ".loctable":
        data = _load_plist(r16_path)
        if data is not None:
            patched, changed = _ensure_iphone_and_plain_keys(data)
            if changed:
                _save_binary_plist(r16_path, patched)
    return True

def fix_root(ip8_mnt: pathlib.Path, r16_mnt: pathlib.Path) -> tuple[int, int, int]:
    merged_cnt = 0
    copied_cnt = 0
    fallback_cnt = 0
    handled_rel: set[str] = set()

    for rel in MERGE_WITH_IPAD_FALLBACK:
        ip8_f = ip8_mnt / rel
        r16_f = r16_mnt / rel
        if ip8_f.is_file() and r16_f.parent.is_dir():
            if _merge_ip8_over_ipad_loctable(ip8_f, r16_f):
                merged_cnt += 1
                handled_rel.add(rel)

    for rel in EXPLICIT_IP8_COPIES:
        ip8_f = ip8_mnt / rel
        r16_f = r16_mnt / rel
        if _copy_ip8_file(ip8_f, r16_f):
            copied_cnt += 1
            handled_rel.add(rel)

    for root_sub in ("System/Library", "Applications"):
        base_dir = r16_mnt / root_sub
        if not base_dir.is_dir():
            continue
        for loc in base_dir.rglob("*.loctable"):
            if not loc.is_file() or loc.is_symlink():
                continue
            rel = loc.relative_to(r16_mnt).as_posix()
            if rel in handled_rel:
                continue
            data = _load_plist(loc)
            if data is None:
                continue
            non_meta = [k for k in data.keys() if isinstance(k, str) and not k.startswith("LocProvenance")]
            has_ipad = any(k.endswith("~ipad") for k in non_meta)
            has_iphone = any(k.endswith("~iphone") for k in non_meta)
            has_plain = any("~" not in k for k in non_meta)
            if has_ipad and not has_iphone and not has_plain:
                ip8_cand = ip8_mnt / rel
                if ip8_cand.is_file() and _merge_ip8_over_ipad_loctable(ip8_cand, loc):
                    fallback_cnt += 1
                else:
                    patched, changed = _ensure_iphone_and_plain_keys(data)
                    if changed:
                        _save_binary_plist(loc, patched)
                        fallback_cnt += 1

    return merged_cnt, copied_cnt, fallback_cnt

def main() -> int:
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} <ip8_mnt> <r16_mnt>", file=sys.stderr)
        return 2
    ip8_mnt = pathlib.Path(sys.argv[1])
    r16_mnt = pathlib.Path(sys.argv[2])
    if not ip8_mnt.is_dir() or not r16_mnt.is_dir():
        print(f"[!] invalid mount paths: ip8={ip8_mnt} r16={r16_mnt}", file=sys.stderr)
        return 1
    m, c, fb = fix_root(ip8_mnt, r16_mnt)
    print(f"[*] iPhone 8 loctable/asset fix: merged={m}, copied={c}, sweep_fixed={fb}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
