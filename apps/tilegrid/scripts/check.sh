#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
swiftc -frontend -parse ios/TileGrid/*.swift ios/TileGridTests/*.swift ios/TileGridUITests/*.swift
swiftc -O ios/TileGrid/{Model,Storage,Geometry}.swift ios/TileGridTests/CoreChecks.swift scripts/Check.swift -o .build/check
.build/check
