#!/usr/bin/env python3
"""Validate the complete packaged Android resource set and source isolation."""
from pathlib import Path
from xml.etree import ElementTree as ET
import re
import sys
from collections import Counter

root = Path(__file__).resolve().parents[1] / "android"
main = root / "app/src/main"
suffixes = ["", "-b+zh+Hant", "-zh-rCN", "-ja", "-ko", "-de", "-fr", "-es", "-pt-rBR", "-it"]
forbidden = re.compile(r"256btc\.com|com\.lauraco|com\.noobclaw|laura|github\.com|\$14\.99", re.I)
placeholder = re.compile(r"\b(?:TODO|FIXME|TBD|TRANSLATE|PLACEHOLDER)\b|^\[en\]|^\?+$", re.I)
tokens = re.compile(r"%\d+\$[dsf]")
errors = []
base = {}
for suffix in suffixes:
    folder = "values" + suffix
    entries = {}
    for item in ET.parse(main / "res" / folder / "strings.xml").findall("string"):
        key = item.attrib["name"]
        val = "".join(item.itertext()).strip()
        if key in entries or not val or placeholder.search(val) or "%" in tokens.sub("", val):
            errors.append(f"{folder}/{key}: duplicate, empty or invalid value")
        entries[key] = val
    if not suffix:
        base = entries
    if entries.keys() != base.keys():
        errors.append(f"{folder}: key mismatch {entries.keys() ^ base.keys()}")
    for key, value in entries.items():
        if Counter(tokens.findall(value)) != Counter(tokens.findall(base.get(key, ""))):
            errors.append(f"{folder}/{key}: format mismatch")
        if suffix and value == base.get(key) and (key, suffix) not in {
            ("date", "-fr"), ("email", "-it"), ("export_pdf", "-de"),
            ("personal", "-es"), ("text_field", "-de")
        }:
            errors.append(f"{folder}/{key}: English fallback")
    print(f"{folder}: {len(entries)}/{len(base)}")

sources = []
for path in root.rglob("*"):
    if not path.is_file() or set(path.relative_to(root).parts) & {"build", ".gradle", ".kotlin"}:
        continue
    data = path.read_bytes().replace(b"\0", b"").decode("utf8", errors="ignore")
    if forbidden.search(data):
        errors.append(f"{path}: forbidden string")
    if path.suffix == ".kt":
        if re.search(r"\bR\.", data) and "import com.qunsheng.formdock.R\n" not in data:
            errors.append(f"{path}: missing explicit R import")
        if re.search(r"PdfDocument\(\)\s*\.use|\bproduceState\b", data):
            errors.append(f"{path}: unsafe API")
        sources.append(data)
    if path.suffix == ".xml":
        ET.parse(path)
code = "\n".join(sources)
missing = set(re.findall(r"R\.string\.(\w+)", code)) - base.keys()
if missing or "https://bigpump.cc/privacy/" not in code:
    errors.append(f"Missing string references or policy URL: {missing}")
if errors:
    sys.exit("\n".join(errors))
print(f"10/10 languages · {len(base)} keys · 100% parity · 0 forbidden strings")
