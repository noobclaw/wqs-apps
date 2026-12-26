#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/verify.py
work=$(mktemp -d scripts/.check-XXXXXX)
trap 'rm -rf "$work"' EXIT
swiftc -frontend -parse ios/TurnIndex*/*.swift
sources=(ios/TurnIndex/{Ledger,Export}.swift scripts/smoke.swift)
if [[ $(uname -s) == Darwin ]]; then
    sources+=(ios/TurnIndex/Audio.swift)
fi
swiftc -warnings-as-errors -O -module-cache-path "$work/modules" "${sources[@]}" -o "$work/check"
"$work/check" "$work"
python3 - "$work" <<'PY'
from pathlib import Path
from xml.etree import ElementTree as ET
from zipfile import ZipFile
import json,sys
folder=Path(sys.argv[1])
with ZipFile(folder/"TurnIndex-Backup.zip") as z:
    assert z.testzip() is None and len(z.namelist())==201 and json.loads(z.read("metadata.json"))
    for i in range(100):
        name=f"project{i}"
        p=json.loads(z.read(name+".json"))
        assert p["id"]==name and p["speakers"][0]["name"]=="Dr. Sarah Lin & <Team>"
        assert z.read(name+".txt")== (folder/(name+".txt")).read_bytes()
        for ext in ("txt","md"):
            body=(folder/(name+"."+ext)).read_text()
            assert "[00:00] Dr. Sarah Lin & <Team>" in body and p["turns"][0]["text"] in body
        with ZipFile(folder/(name+".docx")) as doc:
            assert set(doc.namelist())=={"[Content_Types].xml","_rels/.rels","word/document.xml"}
            for member in doc.namelist():
                tree=ET.fromstring(doc.read(member))
                if member=="word/document.xml":
                    body="".join(tree.itertext())
                    assert "[00:00] Dr. Sarah Lin & <Team>" in body and f"A < B & 你好 {i}" in body
print("100 DOCX documents and all 201 library ZIP entries extracted and verified")
PY
