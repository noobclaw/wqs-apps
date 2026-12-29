#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .cache
export CLANG_MODULE_CACHE_PATH="$PWD/.cache"
SDK=$(xcrun --show-sdk-path)
python3 - <<'PY'
import zipfile
with zipfile.ZipFile(".cache/test.kmz","w",zipfile.ZIP_DEFLATED) as archive:
    archive.write("ios/TrackFolio/Kyoto_Fushimi_Ridge.kml","inside/doc.kml")
PY
for mode in debug optimized; do
    flag=-Onone
    limit=1.5
    if [[ $mode == optimized ]]; then flag=-O; limit=0.5; fi
    swiftc "$flag" -I "$SDK/usr/include/libxml2" -Xcc -I"$SDK/usr/include/libxml2" \
        ios/TrackFolio/{Track,Vault,Document,Store}.swift ios/TrackFolioTests/Checks.swift scripts/main.swift -o ".cache/$mode"
    ".cache/$mode" "$PWD" "$limit"
done
