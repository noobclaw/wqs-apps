#!/usr/bin/env python3
"""Validate Billstead's shipped tables, direct Swift lookups, metadata and isolation."""
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

IOS = Path(__file__).resolve().parents[1] / "ios"
RES = IOS / "Billstead" / "Resources"
LANGUAGES = "en zh-Hant zh-Hans ja ko de fr es pt-BR it".split()
BLOCKED = re.compile(rb"256btc\.com|com\.lauraco|com\.noobclaw|laura|github\.com", re.I)
PAIR = re.compile(r'("(?:[^"\\]|\\.)*")\s*=\s*("(?:[^"\\]|\\.)*");')
errors = []


def read(file):
    table = {}
    if not file.is_file():
        errors.append(f"missing {file}")
        return table
    for line_no, line in enumerate(file.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip():
            continue
        match = PAIR.fullmatch(line.strip())
        try:
            if not match:
                raise ValueError("malformed .strings entry")
            key, value = map(json.loads, match.groups())
            if key in table or not key.strip() or not value.strip():
                raise ValueError(f"duplicate or empty entry {key!r}")
            if re.search(r"TODO|FIXME|PLACEHOLDER|\{\{|\[UNTRANSLATED\]", value):
                raise ValueError(f"unfinished translation {key}")
            table[key] = value
        except ValueError as error:
            errors.append(f"{file}:{line_no}: {error}")
    return table


def main():
    files = []
    tables = {}
    for code in LANGUAGES:
        root = RES / (code + ".lproj")
        for name in ("Localizable", "InfoPlist"):
            path = root / (name + ".strings")
            files.append(str(path))
            table = read(path)
            tables[code, name] = table
            source = tables["en", name]
            if not source or set(table) != set(source):
                errors.append(f"{code}/{name} missing {source.keys()-table.keys()}, extra {table.keys()-source.keys()}")
            if name == "InfoPlist" and "NSPhotoLibraryAddUsageDescription" not in table:
                errors.append(f"{code} missing photo purpose")
            if code != "en":
                for key, text in table.items():
                    if source.get(key) == text and len(text.split()) >= 3:
                        errors.append(f"{code}: untranslated {key}")
        print(f"{code:8} {len(tables[code,'Localizable'])} labels + {len(tables[code,'InfoPlist'])} permission")
    if shutil.which("plutil") and sys.platform == "darwin":
        if subprocess.run(["plutil", "-lint", "-s", *files]).returncode:
            errors.append("plutil failed")
    keys = set()
    for file in IOS.rglob("*"):
        if not file.is_file() or any(x in {".build", "ci-out", "DerivedData"} or x.endswith(".xcodeproj") for x in file.parts):
            continue
        if BLOCKED.search(file.read_bytes()):
            errors.append(f"forbidden association: {file}")
        if file.suffix == ".swift" and IOS / "Billstead" in file.parents:
            text = file.read_text()
            keys.update(re.findall(r'(?:tr\(\s*|NumberField\(\s*title:\s*)"([^"]+)"', text))
            for choice in re.findall(r'tr\([^()]*?\?\s*"([^"]+)"\s*:\s*"([^"]+)"', text):
                keys.update(choice)
            if file.name in {"Models.swift", "ReceivablesLedgerBar.swift"}:
                for line in text.splitlines():
                    if "case " in line:
                        keys.update(re.findall(r'\b\w+ = "([^"]+)"', line))
            if file.name == "PaywallView.swift":
                for pair in re.findall(r'\(\s*"[\w.]+",\s*"([^"]+)",\s*"([^"]+)"', text):
                    keys.update(pair)
    missing = keys - tables["en", "Localizable"].keys()
    if missing:
        errors.append(f"Swift labels missing: {sorted(missing)}")
    if errors:
        sys.exit("\n".join(errors))
    print("PASS 10/10 languages, 100% parity, syntax and association checks passed")


if __name__ == "__main__":
    main()
