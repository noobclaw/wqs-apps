#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/verify.py
swiftc -frontend -parse ios/LotMatte*/*.swift
mkdir -p scripts/.build
swiftc -O -module-cache-path scripts/.build ios/LotMatte/{Matte,Queue}.swift ios/LotMatteTests/PipelineTests.swift scripts/smoke.swift -o scripts/.build/check
scripts/.build/check "$@"
python3 - <<'PY'
from zipfile import ZipFile
from pathlib import Path
folder = Path("scripts/.build/smoke")
with ZipFile(folder/"batch.zip") as archive:
    assert archive.namelist() == [f"sku-{i:03d}.png" for i in range(1,101)]
    for name in archive.namelist():
        assert archive.read(name) == (folder/name).read_bytes()
print("100 ZIP entries extracted and verified")
PY
