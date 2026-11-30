#!/usr/bin/env python3
"""Verify 10-language localization completeness, zh-Hans quality, format parity, and bundle output."""

from __future__ import annotations

import argparse
from collections import Counter
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
LOCALIZABLE_PATH = ROOT / "RoamControl/Resources/Localizable.xcstrings"
INFOPLIST_STRINGS_PATH = ROOT / "RoamControl/Resources/InfoPlist.xcstrings"
INFOPLIST_PATH = ROOT / "Configuration/RoamControl-Info.plist"
PBXPROJ_PATH = ROOT / "RoamControl.xcodeproj/project.pbxproj"

REQUIRED_LANGUAGES = (
    "en",
    "zh-Hans",
    "zh-Hant",
    "he",
    "ar",
    "ja",
    "vi",
    "fr",
    "de",
    "es",
)

REQUIRED_INFOPLIST_KEYS = (
    "CFBundleDisplayName",
    "CFBundleName",
    "NSLocalNetworkUsageDescription",
    "NSLocationWhenInUseUsageDescription",
)

FORBIDDEN_TOKENS = (
    "spoofing",
    "spoofed",
    "localdevvpn",
    "telemetrydeck",
)

# Matches actual ObjC/Swift printf format specifiers (including positional %1$@ and %%)
# while ignoring plain prose percentage signs such as "100% Local" or "100% offline".
FORMAT_SPECIFIER_RE = re.compile(
    r"%(?:%|(?:\d+\$)?(?:[+\-#0]*\d*(?:\.\d+)?)(?:ll|l|hh|h|z|t|j|q)?(?:@|[dDiIuUxXoOfFeEgGaAcCsSp]))"
)

CJK_RE = re.compile(r"[\u4e00-\u9fff]")
LATIN_WORD_RE = re.compile(r"[0-9]*[A-Za-z][A-Za-z0-9]*")

# Proper nouns, technical standards, app/tool names, and units legitimately kept in Latin script inside zh-Hans.
ZH_HANS_ALLOWED_LATIN_TOKENS = frozenset(
    {
        "Roam",
        "Control",
        "GPX",
        "JSON",
        "VPN",
        "iPhone",
        "iOS",
        "Apple",
        "MapKit",
        "Xcode",
        "SideStore",
        "LiveContainer",
        "AltStore",
        "WGS",
        "GCJ",
        "GitHub",
        "IKEv2",
        "IPsec",
        "IPv4",
        "CIDR",
        "UTF",
        "XML",
        "RPPairing",
        "Surge",
        "Loon",
        "Shadowrocket",
        "sing",
        "box",
        "VoiceOver",
        "Wi",
        "Fi",
        "IP",
        "App",
        "SDK",
        "ID",
        "PIN",
        "GPS",
        "DVT",
        "ProxyPlugins",
        "Packet",
        "Tunnel",
        "TUN",
        "packet",
        "tunnel",
        "provider",
        "Property",
        "List",
        "Info",
        "plist",
        "lat",
        "lon",
        "m",
        "s",
        "km",
        "h",
        "mph",
        "mi",
        "yd",
        "3G",
        "4G",
        "5G",
    }
)

ZH_HANS_EXACT_NON_CJK_KEYS = frozenset(
    {
        "Roam Control",
        "GPX",
        "%@ (%@)",
        "%@ · %@",
        "%@, %@",
        "%@. %@",
    }
)


def extract_format_specifiers(text: str) -> Counter[str]:
    """Return canonical multiset of format specifier types (ignoring positional index differences)."""
    counts: Counter[str] = Counter()
    for match in FORMAT_SPECIFIER_RE.finditer(text):
        token = match.group(0)
        if token == "%%":
            counts["%%"] += 1
        else:
            # Normalize positional specifiers like %1$@ -> %@ so reordered languages pass parity.
            normalized = re.sub(r"^%\d+\$", "%", token)
            counts[normalized] += 1
    return counts


def load_xcstrings(path: Path) -> dict:
    assert path.exists(), f"Missing string catalog: {path}"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise AssertionError(f"Invalid JSON in {path}: {exc}") from exc
    assert data.get("sourceLanguage") == "en", f"{path}: sourceLanguage must be 'en'"
    assert data.get("version") == "1.0", f"{path}: version must be '1.0'"
    assert isinstance(data.get("strings"), dict), f"{path}: 'strings' must be an object"
    assert len(data["strings"]) > 0, f"{path}: 'strings' must not be empty"
    return data


def validate_catalog(path: Path, *, check_zh_quality: bool = True) -> dict[str, dict[str, str]]:
    data = load_xcstrings(path)
    strings = data["strings"]
    resolved: dict[str, dict[str, str]] = {}

    missing: list[tuple[str, str]] = []
    empty: list[tuple[str, str]] = []
    bad_state: list[tuple[str, str, object]] = []
    spec_mismatches: list[tuple[str, str, Counter[str], Counter[str]]] = []
    forbidden_hits: list[tuple[str, str, str]] = []

    for key, entry in strings.items():
        locs = entry.get("localizations")
        assert isinstance(locs, dict), f"{path}: key {key!r} missing localizations dict"
        source_specs = extract_format_specifiers(key)
        resolved[key] = {}

        for lang in REQUIRED_LANGUAGES:
            loc = locs.get(lang)
            if not isinstance(loc, dict):
                missing.append((key, lang))
                continue
            unit = loc.get("stringUnit")
            if not isinstance(unit, dict):
                missing.append((key, lang))
                continue
            state = unit.get("state")
            if state != "translated":
                bad_state.append((key, lang, state))
            value = unit.get("value")
            if not isinstance(value, str) or not value.strip():
                empty.append((key, lang))
                continue

            resolved[key][lang] = value

            # Check forbidden tokens
            lowered = value.lower()
            for token in FORBIDDEN_TOKENS:
                if token in lowered:
                    forbidden_hits.append((key, lang, token))

            # Check format-specifier parity against source key (skip for InfoPlist keys where key is identifier)
            if path == LOCALIZABLE_PATH:
                target_specs = extract_format_specifiers(value)
                if source_specs != target_specs:
                    spec_mismatches.append((key, lang, source_specs, target_specs))

    assert not missing, f"{path}: {len(missing)} missing localizations, e.g. {missing[:10]}"
    assert not empty, f"{path}: {len(empty)} empty localizations, e.g. {empty[:10]}"
    assert not bad_state, f"{path}: {len(bad_state)} non-translated states, e.g. {bad_state[:10]}"
    assert not forbidden_hits, f"{path}: forbidden terminology found: {forbidden_hits[:10]}"
    assert not spec_mismatches, (
        f"{path}: {len(spec_mismatches)} format specifier mismatches, e.g. "
        f"{[(k, l, dict(s), dict(t)) for k, l, s, t in spec_mismatches[:10]]}"
    )

    if check_zh_quality:
        # Verify zh-Hans != zh-Hant on Chinese script differences
        diff_count = sum(1 for k in strings if resolved[k]["zh-Hans"] != resolved[k]["zh-Hant"])
        if path == LOCALIZABLE_PATH:
            ratio = diff_count / len(strings)
            assert ratio >= 0.80, (
                f"{path}: zh-Hans and zh-Hant only differ on {diff_count}/{len(strings)} "
                f"({ratio:.1%}); expected >= 80% distinct Simplified vs Traditional script"
            )
        else:
            # InfoPlist descriptions must differ between zh-Hans and zh-Hant
            for key in ("NSLocalNetworkUsageDescription", "NSLocationWhenInUseUsageDescription"):
                assert resolved[key]["zh-Hans"] != resolved[key]["zh-Hant"], (
                    f"{path}: {key} zh-Hans and zh-Hant must differ in script"
                )

        # Verify zero untranslated English leftovers in zh-Hans
        no_cjk: list[tuple[str, str]] = []
        unexpected_latin: list[tuple[str, str, str]] = []
        for key in strings:
            val = resolved[key]["zh-Hans"]
            if key in ("CFBundleDisplayName", "CFBundleName") and path == INFOPLIST_STRINGS_PATH:
                continue
            if not CJK_RE.search(val) and key not in ZH_HANS_EXACT_NON_CJK_KEYS:
                no_cjk.append((key, val))
            stripped = FORMAT_SPECIFIER_RE.sub("", val)
            for word in LATIN_WORD_RE.findall(stripped):
                if word not in ZH_HANS_ALLOWED_LATIN_TOKENS:
                    unexpected_latin.append((key, word, val))

        assert not no_cjk, f"{path}: zh-Hans entries without Chinese characters: {no_cjk[:10]}"
        assert not unexpected_latin, (
            f"{path}: unexpected untranslated English tokens in zh-Hans: {unexpected_latin[:10]}"
        )

    return resolved


def validate_pbxproj_regions() -> None:
    pbxproj = PBXPROJ_PATH.read_text(encoding="utf-8")
    match = re.search(r"knownRegions\s*=\s*\((.*?)\);", pbxproj, re.DOTALL)
    assert match is not None, "Could not find knownRegions in project.pbxproj"
    entries = {
        item.strip().strip('"')
        for item in match.group(1).split(",")
        if item.strip()
    }
    expected = set(REQUIRED_LANGUAGES) | {"Base"}
    missing = sorted(expected - entries)
    assert not missing, f"project.pbxproj knownRegions missing: {missing}"


def validate_infoplist_invariants(info_resolved: dict[str, dict[str, str]]) -> None:
    for key in REQUIRED_INFOPLIST_KEYS:
        assert key in info_resolved, f"InfoPlist.xcstrings missing required key: {key}"

    with INFOPLIST_PATH.open("rb") as stream:
        plist = plistlib.load(stream)
    for key in REQUIRED_INFOPLIST_KEYS:
        assert key in plist and str(plist[key]).strip(), (
            f"Configuration/RoamControl-Info.plist missing base key: {key}"
        )


def validate_swift_applocalization_keys(localizable_keys: set[str]) -> int:
    """Verify every static string literal passed to AppLocalization.string/format exists in Localizable.xcstrings."""
    call_re = re.compile(
        r'AppLocalization\.(?:string|format)\(\s*"((?:[^"\\]|\\.)*)"'
    )
    found_keys: set[str] = set()
    for swift_file in (ROOT / "RoamControl").rglob("*.swift"):
        source = swift_file.read_text(encoding="utf-8")
        for match in call_re.finditer(source):
            raw = match.group(1)
            # Unescape basic Swift string escapes
            decoded = (
                raw.replace(r"\"", '"')
                .replace(r"\n", "\n")
                .replace(r"\t", "\t")
                .replace(r"\\", "\\")
            )
            found_keys.add(decoded)

    missing = sorted(found_keys - localizable_keys)
    assert not missing, (
        f"{len(missing)} AppLocalization keys in Swift source missing from Localizable.xcstrings: "
        f"{missing[:15]}"
    )
    return len(found_keys)


def validate_compiled_app_bundle(app_path: Path) -> None:
    assert app_path.exists() and app_path.is_dir(), f"App bundle not found: {app_path}"

    parsed_tables: dict[str, dict[str, str]] = {}
    for lang in REQUIRED_LANGUAGES:
        lproj = app_path / f"{lang}.lproj"
        assert lproj.is_dir(), f"Missing compiled .lproj directory in {app_path.name}: {lang}.lproj"

        for table_name in ("Localizable.strings", "InfoPlist.strings"):
            strings_file = lproj / table_name
            assert strings_file.is_file(), f"Missing compiled {lang}.lproj/{table_name}"
            proc = subprocess.run(
                ["plutil", "-convert", "json", "-o", "-", str(strings_file)],
                check=True,
                capture_output=True,
                text=True,
            )
            table = json.loads(proc.stdout)
            assert isinstance(table, dict) and len(table) > 0, (
                f"Compiled {lang}.lproj/{table_name} is empty"
            )
            if table_name == "Localizable.strings":
                parsed_tables[lang] = table

    # Verify compiled zh-Hans and zh-Hant tables are distinct and accurate
    assert parsed_tables["zh-Hans"] != parsed_tables["zh-Hant"], (
        "Compiled zh-Hans.lproj and zh-Hant.lproj Localizable.strings must not be identical"
    )
    assert parsed_tables["zh-Hans"].get("Settings") == "设置", (
        f"Unexpected zh-Hans Settings translation: {parsed_tables['zh-Hans'].get('Settings')!r}"
    )
    assert parsed_tables["zh-Hant"].get("Settings") == "設定", (
        f"Unexpected zh-Hant Settings translation: {parsed_tables['zh-Hant'].get('Settings')!r}"
    )


def main() -> None:
    parser = argparse.ArgumentParser(description="Verify Roam Control localization integrity.")
    parser.add_argument(
        "--app-bundle",
        type=Path,
        default=Path(os.environ["ROAMCONTROL_APP_BUNDLE"])
        if os.environ.get("ROAMCONTROL_APP_BUNDLE")
        else None,
        help="Optional path to compiled RoamControl.app to verify emitted .lproj directories.",
    )
    args = parser.parse_args()

    localizable = validate_catalog(LOCALIZABLE_PATH, check_zh_quality=True)
    infoplist = validate_catalog(INFOPLIST_STRINGS_PATH, check_zh_quality=True)
    validate_pbxproj_regions()
    validate_infoplist_invariants(infoplist)
    swift_key_count = validate_swift_applocalization_keys(set(localizable.keys()))

    zh_diff = sum(
        1 for k in localizable if localizable[k]["zh-Hans"] != localizable[k]["zh-Hant"]
    )

    bundle_msg = ""
    if args.app_bundle is not None:
        validate_compiled_app_bundle(args.app_bundle)
        bundle_msg = f" + compiled app bundle verified ({len(REQUIRED_LANGUAGES)} .lproj directories)"

    print(
        "Localization checks passed: "
        f"{len(localizable)} Localizable keys x {len(REQUIRED_LANGUAGES)} languages, "
        f"{len(infoplist)} InfoPlist keys x {len(REQUIRED_LANGUAGES)} languages, "
        f"{swift_key_count} AppLocalization call-site keys verified, "
        f"zh-Hans/zh-Hant distinct on {zh_diff}/{len(localizable)} "
        f"({zh_diff / len(localizable):.1%}){bundle_msg}."
    )


if __name__ == "__main__":
    try:
        main()
    except AssertionError as exc:
        print(f"Localization verification FAILED: {exc}", file=sys.stderr)
        sys.exit(1)
