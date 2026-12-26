#!/usr/bin/env python3
"""Validate native tables and account isolation without any third-party packages."""
import json
import re
import sys
from pathlib import Path

ios = Path(__file__).resolve().parents[1] / "ios"
app = ios / "FormDock"
root = app / "Resources"
codes = "en zh-Hant zh-Hans ja ko de fr es pt-BR it".split()
forbidden = ("256btc.com", "com.lauraco", "com.noobclaw", "laura", "github.com")
errors = []
entry = re.compile(r'("(?:\\.|[^"\\])*")\s*=\s*("(?:\\.|[^"\\])*")\s*;')
if {p.stem for p in root.glob("*.lproj")} != set(codes):
    errors.append("Unexpected localizations")


def read_table(path):
    values = {}
    for number, line in enumerate(path.read_text(encoding="utf8").splitlines(), 1):
        match = entry.fullmatch(line.strip())
        if not match:
            errors.append(f"{path}:{number} invalid entry")
            continue
        k, v = map(json.loads, match.groups())
        if k in values or not v.strip() or re.search(r"TODO|FIXME|TBD|PLACEHOLDER|\{\{", v):
            errors.append(f"{path}:{number} duplicate or invalid {k}")
        values[k] = v
    return values


reference = {}
for lang in codes:
    for name in ("Localizable", "InfoPlist"):
        table = read_table(root / f"{lang}.lproj" / f"{name}.strings")
        base = reference.setdefault(name, table)
        if table.keys() != base.keys():
            errors.append(f"{lang} {name} mismatched keys {table.keys() ^ base.keys()}")
        for key in table.keys() & base.keys():
            if re.findall(r'%[\d$]*[@df]', table[key]) != re.findall(r'%[\d$]*[@df]', base[key]):
                errors.append(f"{lang} mismatched placeholders {key}")
        # Cognates that genuinely share the English spelling.
        shared = {"de": {"text"}, "es": {"personal"}, "it": {"email"},
                  "fr": {"page", "pages", "date", "signature"}}
        if lang != "en":
            identical = {k for k in base if table.get(k) == base[k]}
            identical -= shared.get(lang, set()) | {"CFBundleDisplayName"}
            if identical:
                errors.append(f"{lang} {name} untranslated keys {identical}")
    print(f"{lang:7} {len(reference['Localizable'])} app strings + {len(base)} InfoPlist entries checked")

if set(reference["InfoPlist"]) != {"CFBundleDisplayName", "NSPhotoLibraryAddUsageDescription"}:
    errors.append("Missing localized Photos permission")
swift = "\n".join(p.read_text() for p in app.rglob("*.swift"))
used = set(re.findall(r'\blocalized\(\s*"(\w+)"\)', swift))
used.update("personal fullName company email phone address title tax today black blue slate signature initials blank filled signed ready needs draft all shortVault check date unlocked".split())
used.update(f"{prefix}{i}" for prefix in ("detail", "benefit") for i in range(4))
if used - reference["Localizable"].keys():
    errors.append(f"Missing keys {used - reference['Localizable'].keys()}")
for path in ios.rglob("*"):
    if not path.is_file() or any(s in {".build", "ci-out", "DerivedData", "build"} or s.endswith(".xcodeproj") for s in path.parts):
        continue
    data = path.read_bytes().lower()
    for word in forbidden:
        if any(word.encode(codec) in data for codec in ("utf8", "utf-16be", "utf-16le")):
            errors.append(f"{path} forbidden association {word}")
if errors:
    sys.exit("\n".join(errors))
print(f"10/10 languages · 100% parity · {len(reference['Localizable'])} strings · 0 forbidden strings")
