#!/usr/bin/env python3
"""Validate Billstead Android resources and scan the entire source tree."""
import re
import sys
from pathlib import Path
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[1] / "android"
RES = ROOT / "app/src/main/res"
DIRS = ("values", "values-b+zh+Hant", "values-zh-rCN", "values-ja", "values-ko",
        "values-de", "values-fr", "values-es", "values-pt-rBR", "values-it")
DENY = (b"256btc.com", b"com.lauraco", b"com.noobclaw", b"laura", b"github.com")
FORMAT = re.compile(r"%[1-9]\d*\$[ds]")
PLACEHOLDER = re.compile(r"\b(?:FIXME|TBD|placeholder|untranslated|lorem ipsum)\b|^\[[a-zA-Z_-]+\]|\?{3}", re.I)
IDENTICAL = {
    "values-de": {"name"},
    "values-fr": {"client", "clients", "description", "signature", "total"},
    "values-es": {"subtotal", "total"},
    "values-pt-rBR": {"subtotal", "total"},
}


def read(folder):
    path = RES / folder / "strings.xml"
    root = ET.parse(path).getroot()
    if root.tag != "resources":
        raise ValueError(path)
    rows = {}
    for node in root:
        key = node.get("name", "")
        value = (node.text or "").strip()
        if (node.tag != "string" or len(node) or not re.fullmatch("[a-z][a-z0-9_]*", key)
                or key in rows or not value or "TODO" in value or PLACEHOLDER.search(value)
                or re.search(r"(?<!\\)['\"]", value)
                or "%" in FORMAT.sub("", value.replace("%%", ""))):
            raise ValueError(f"{folder}/{key}: invalid or duplicate value {value!r}")
        rows[key] = value
    if not rows:
        raise ValueError(f"No strings in {path}")
    return rows


def verify():
    source = read(DIRS[0])
    for folder in DIRS:
        rows = read(folder)
        if rows.keys() != source.keys():
            raise ValueError(f"{folder}: differing keys {rows.keys() ^ source.keys()}")
        for key, value in rows.items():
            if sorted(FORMAT.findall(value)) != sorted(FORMAT.findall(source[key])):
                raise ValueError(f"{folder}/{key}: format parameters differ")
            if (folder != DIRS[0] and value == source[key] and key not in {"app_name", "pro"}
                    and key not in IDENTICAL.get(folder, set())):
                raise ValueError(f"{folder}/{key}: untranslated English")
        print(f"{folder}: {len(rows)}/{len(source)} (100%)")
    for path in ROOT.rglob("*"):
        if not path.is_file() or set(path.relative_to(ROOT).parts) & {"build", ".gradle", ".kotlin"}:
            continue
        raw = path.read_bytes()
        if any(word in raw.lower() for word in DENY):
            raise ValueError(f"Forbidden association in {path}")
        if path.suffix == ".xml":
            ET.parse(path)
        if path.suffix == ".kt":
            missing = set(re.findall(r"\bR\.string\.(\w+)", raw.decode())) - source.keys()
            if missing:
                raise ValueError(f"{path}: missing strings {missing}")
    print("10/10 languages matched 100%, 0 forbidden strings")


if __name__ == "__main__":
    try:
        verify()
    except (OSError, ValueError, ET.ParseError) as exc:
        sys.exit(str(exc))
