#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output="$PWD/.tmp/reader-tests"
test -f "$output/libSwiftSoup.dylib" || { echo "Run bash scripts/check-reader.sh first to build SwiftSoup." >&2; exit 2; }
xcrun swiftc -swift-version 5 -O -parse-as-library -I "$output" -L "$output" -lSwiftSoup \
    -target "$(uname -m)-apple-macosx13.0" \
    -I Sources/CXPath -Xcc -I"$(xcrun --show-sdk-path)/usr/include/libxml2" \
    -module-cache-path "$output/module-cache" -module-name ReaderProbe \
    Sources/LegadoImport/*.swift Sources/LegadoReader/*.swift Sources/ReaderProbe/main.swift \
    -Xlinker -rpath -Xlinker "$output" -o "$output/reader-probe"
"$output/reader-probe" "$@"
