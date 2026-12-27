#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "$PWD/scripts/check.XXXXXX")
trap 'rm -rf "$work"' EXIT
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$work/modules}"
swiftc -O -suppress-warnings ios/TrackCrate/{Batch,Engine,LayerIII}.swift ios/TrackCrateTests/MP3Quality.swift scripts/main.swift -o "$work/stress"
for stage in quality portable native; do
  dir="$work/$stage"
  mkdir "$dir"
  "$work/stress" "$dir" "--$stage"
  if [[ "$stage" == quality ]]; then continue; fi
  python3 - "$dir" <<'PY'
import sys,zipfile
from pathlib import Path
root=Path(sys.argv[1])
with zipfile.ZipFile(root/"batch.zip") as z:
    assert z.namelist()==[f"clip-{i:03}.mp3" for i in range(1,13)]
    z.extractall(root/"unpack")
    for name in z.namelist():
        data=(root/"unpack"/name).read_bytes()
        assert data[:4]==b"ID3\3" and data[31:33]==b"\xff\xfb"
        assert data==(root/name).read_bytes()
print("ZIP round trip PASS",root.name)
PY
  afinfo "$dir/clip-001.mp3"
done
