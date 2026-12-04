#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

output="$PWD/.tmp/reader-tests"
target="${MACOS_TARGET:-$(uname -m)-apple-macosx13.0}"
sdk="$(xcrun --show-sdk-path)"

bash scripts/build-macos-modules.sh "$output"

test_sources=()
while IFS= read -r line; do test_sources+=("$line"); done < <(find Tests/ReaderTests -name '*.swift' | sort)

xcrun swiftc -swift-version 5 -O -parse-as-library \
    -target "$target" -module-cache-path "$output/module-cache" \
    -module-name ReaderChecks \
    -I "$output" -L "$output" \
    -I Sources/CXPath -Xcc -I"$sdk/usr/include/libxml2" \
    -lYueduCore -lLegadoReader -lLegadoImport -lSwiftSoup \
    "${test_sources[@]}" \
    -Xlinker -rpath -Xlinker "$output" -o "$output/reader-checks"

"$output/reader-checks"
python3 scripts/check-webkit.py
