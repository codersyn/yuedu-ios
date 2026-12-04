#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

output="$PWD/.tmp/reader-tests"
target="${MACOS_TARGET:-$(uname -m)-apple-macosx13.0}"
sdk="$(xcrun --show-sdk-path)"

bash scripts/build-macos-modules.sh "$output"

xcrun swiftc -swift-version 5 -O -parse-as-library \
    -target "$target" -module-cache-path "$output/module-cache" \
    -module-name ReaderProbe \
    -I "$output" -L "$output" -lLegadoReader -lLegadoImport -lSwiftSoup \
    -I Sources/CXPath -Xcc -I"$sdk/usr/include/libxml2" \
    Sources/ReaderProbe/main.swift \
    -Xlinker -rpath -Xlinker "$output" -o "$output/reader-probe"

"$output/reader-probe" "$@"
