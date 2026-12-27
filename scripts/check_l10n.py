#!/usr/bin/env python3
"""
Validates localization assets across Pulse Log:
1. Parses all .strings files and checks syntax.
2. Verifies 100% key parity between zh-Hans.lproj and en.lproj pairs.
3. Verifies printf format specifier parity (%@, %d, %lld, %.1f, etc.) between zh-Hans and en.
4. Verifies MoveKitCatalog en.json covers all 697 exercises and foods_en.json covers all 167 foods with zero Chinese characters.
5. With --strict-swift, flags remaining hardcoded Chinese string literals in production Swift files (excluding allowed bilingual/data files).
"""

import argparse
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CN_RE = re.compile(r"[\u4e00-\u9fff]")
FMT_RE = re.compile(r"%(?:\d+\$)?[-+#0]*(?:\d+|\*)?(?:\.(?:\d+|\*))?(?:hh|h|ll|l|q|L|z|t|j)?[@dDuUxXoOfeEgGcCsSpaAF]")

# Production Swift files allowed to contain Chinese literals (data/constants/fallbacks/keywords)
ALLOWED_SWIFT_CN_FILES = {
    "Sources/CoreDomain/Localization/AppLanguage.swift",        # "简体中文"
    "Sources/CoreDomain/Models/CommonTypes.swift",              # MuscleGroup.zhName backward-compat
    "Sources/CoreDomain/Models/Nutrition.swift",                # defaultServingLabel = "100克"
    "Sources/CoreDomain/Calculators/BodyMetricsCalculator.swift", # BMICategory.zhLabel / SleepStage.zhLabel
    "Sources/LocalDatabase/AppDatabase.swift",                  # immutable v1_initial migration SQL
    "Sources/LocalDatabase/Records/NutritionRecords.swift",     # fallback "100克"
    "Sources/MoveKitCatalog/StarterTemplatesSeeder.swift",      # canonical Chinese seed strings
    "Sources/MoveKitCatalog/LocalizedCatalog.swift",            # Chinese category/starter/serving keys
    "Sources/HealthBridge/ShortcutsSyncParser.swift",           # Chinese keyword parsing for Shortcuts
    "Sources/HealthBridge/LocalizedActivityType.swift",         # canonical Chinese activity keys
    "Sources/HealthBridge/MotionActivityAggregator.swift",      # canonical Chinese activity storage
    "Sources/HealthBridge/HealthKitAdapter.swift",              # canonical Chinese activity storage
    "Sources/AppUI/Features/Workout/Exercise3DPlayerCard.swift", # EN->ZH dictionary for 3D player (bypassed in en)
}


def parse_strings_file(path: Path) -> dict[str, str]:
    text = path.read_text(encoding="utf-8")
    # Strip /* ... */ and // ... comments outside quotes
    entries: dict[str, str] = {}
    i = 0
    n = len(text)

    def skip_ws_and_comments(idx: int) -> int:
        while idx < n:
            if text[idx].isspace():
                idx += 1
            elif text.startswith("//", idx):
                nl = text.find("\n", idx)
                idx = n if nl == -1 else nl + 1
            elif text.startswith("/*", idx):
                end = text.find("*/", idx + 2)
                if end == -1:
                    raise ValueError(f"{path}: unterminated block comment")
                idx = end + 2
            else:
                break
        return idx

    def read_quoted(idx: int) -> tuple[str, int]:
        if idx >= n or text[idx] != '"':
            line_no = text.count("\n", 0, idx) + 1
            raise ValueError(f"{path}:{line_no}: expected '\"', got {text[idx:idx+10]!r}")
        idx += 1
        chars: list[str] = []
        while idx < n:
            ch = text[idx]
            if ch == "\\":
                if idx + 1 >= n:
                    raise ValueError(f"{path}: trailing backslash")
                nxt = text[idx + 1]
                if nxt == "n":
                    chars.append("\n")
                elif nxt == "t":
                    chars.append("\t")
                elif nxt == '"':
                    chars.append('"')
                elif nxt == "\\":
                    chars.append("\\")
                else:
                    chars.append("\\" + nxt)
                idx += 2
            elif ch == '"':
                return "".join(chars), idx + 1
            else:
                chars.append(ch)
                idx += 1
        raise ValueError(f"{path}: unterminated string literal")

    while True:
        i = skip_ws_and_comments(i)
        if i >= n:
            break
        key, i = read_quoted(i)
        i = skip_ws_and_comments(i)
        if i >= n or text[i] != "=":
            line_no = text.count("\n", 0, i) + 1
            raise ValueError(f"{path}:{line_no}: expected '=' after key {key!r}")
        i += 1
        i = skip_ws_and_comments(i)
        val, i = read_quoted(i)
        i = skip_ws_and_comments(i)
        if i >= n or text[i] != ";":
            line_no = text.count("\n", 0, i) + 1
            raise ValueError(f"{path}:{line_no}: expected ';' after value for key {key!r}")
        i += 1
        if key in entries:
            raise ValueError(f"{path}: duplicate key {key!r}")
        entries[key] = val

    return entries


def extract_format_specifiers(s: str) -> list[str]:
    # Replace escaped %% before matching
    cleaned = s.replace("%%", "")
    return FMT_RE.findall(cleaned)


def check_strings_pairs() -> list[str]:
    errors: list[str] = []
    zh_files = sorted(ROOT.rglob("zh-Hans.lproj/*.strings"))
    for zh_path in zh_files:
        if ".build" in zh_path.parts or ".git" in zh_path.parts:
            continue
        en_path = zh_path.parent.parent / "en.lproj" / zh_path.name
        if not en_path.exists():
            errors.append(f"Missing English counterpart for {zh_path.relative_to(ROOT)}")
            continue
        try:
            zh_map = parse_strings_file(zh_path)
            en_map = parse_strings_file(en_path)
        except ValueError as exc:
            errors.append(str(exc))
            continue

        zh_keys = set(zh_map.keys())
        en_keys = set(en_map.keys())
        missing_in_en = sorted(zh_keys - en_keys)
        missing_in_zh = sorted(en_keys - zh_keys)
        if missing_in_en:
            errors.append(f"{en_path.relative_to(ROOT)} missing {len(missing_in_en)} keys: {missing_in_en[:5]}")
        if missing_in_zh:
            errors.append(f"{zh_path.relative_to(ROOT)} missing {len(missing_in_zh)} keys: {missing_in_zh[:5]}")

        for key in sorted(zh_keys & en_keys):
            en_val = en_map[key]
            if CN_RE.search(en_val):
                errors.append(f"{en_path.relative_to(ROOT)} key {key!r} still contains Chinese: {en_val!r}")
            zh_fmts = extract_format_specifiers(zh_map[key])
            en_fmts = extract_format_specifiers(en_val)
            if sorted(zh_fmts) != sorted(en_fmts):
                errors.append(
                    f"Format specifier mismatch for {key!r} in {zh_path.relative_to(ROOT)}: "
                    f"zh={zh_fmts} vs en={en_fmts}"
                )
    return errors


def check_catalog_jsons() -> list[str]:
    errors: list[str] = []
    res_dir = ROOT / "Sources" / "MoveKitCatalog" / "Resources"

    ex_path = res_dir / "exercises.json"
    en_ex_path = res_dir / "en.json"
    if en_ex_path.exists():
        exercises = json.loads(ex_path.read_text(encoding="utf-8"))["exercises"]
        en_data = json.loads(en_ex_path.read_text(encoding="utf-8"))
        en_map = en_data.get("exercises", {})
        slugs = {e["slug"] for e in exercises}
        missing = sorted(slugs - set(en_map.keys()))
        if missing:
            errors.append(f"en.json missing {len(missing)} exercise slugs: {missing[:5]}")
        for slug, entry in en_map.items():
            desc = entry.get("description", "") if isinstance(entry, dict) else str(entry)
            if not desc.strip():
                errors.append(f"en.json has empty description for {slug}")
            if CN_RE.search(desc):
                errors.append(f"en.json contains Chinese for {slug}: {desc[:40]}")

    foods_zh_path = res_dir / "foods_zh_cn.json"
    foods_en_path = res_dir / "foods_en.json"
    if foods_en_path.exists():
        zh_foods = json.loads(foods_zh_path.read_text(encoding="utf-8"))["foods"]
        en_foods_data = json.loads(foods_en_path.read_text(encoding="utf-8"))
        en_foods = en_foods_data.get("foods", {})
        ids = {f["id"] for f in zh_foods}
        missing = sorted(ids - set(en_foods.keys()))
        if missing:
            errors.append(f"foods_en.json missing {len(missing)} food IDs: {missing[:5]}")
        for fid, entry in en_foods.items():
            for field in ("name", "category", "defaultServingLabel"):
                val = entry.get(field, "")
                if not val.strip():
                    errors.append(f"foods_en.json missing {field} for {fid}")
                if CN_RE.search(val):
                    errors.append(f"foods_en.json contains Chinese in {field} for {fid}: {val}")

    return errors


def check_swift_hardcoded_chinese() -> list[str]:
    errors: list[str] = []
    for base in ("Sources", "App", "WatchApp"):
        base_dir = ROOT / base
        if not base_dir.exists():
            continue
        for swift_file in sorted(base_dir.rglob("*.swift")):
            rel = str(swift_file.relative_to(ROOT))
            if rel in ALLOWED_SWIFT_CN_FILES:
                continue
            for idx, line in enumerate(swift_file.read_text(encoding="utf-8").splitlines(), 1):
                stripped = line.strip()
                if stripped.startswith("//") or stripped.startswith("/*") or stripped.startswith("*"):
                    continue
                for m in re.finditer(r'"([^"\\]|\\.)*"', line):
                    if CN_RE.search(m.group(0)):
                        errors.append(f"{rel}:{idx}: hardcoded Chinese string literal {m.group(0)}")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--strict-swift", action="store_true", help="Fail on hardcoded Chinese literals in Swift files")
    args = parser.parse_args()

    errors = []
    errors.extend(check_strings_pairs())
    errors.extend(check_catalog_jsons())
    if args.strict_swift:
        errors.extend(check_swift_hardcoded_chinese())

    if errors:
        print(f"Localization check FAILED with {len(errors)} error(s):")
        for e in errors[:50]:
            print(f"  - {e}")
        if len(errors) > 50:
            print(f"  ... and {len(errors) - 50} more")
        return 1

    zh_count = len(list(ROOT.rglob("zh-Hans.lproj/*.strings")))
    print(f"Localization check PASSED ({zh_count} .strings pair(s) validated).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
