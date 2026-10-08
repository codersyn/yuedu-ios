#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/android-regex-flags.sh
output="$PWD/.tmp/reader-tests"
# check-reader.sh prepares the exact same parser library first.
xcrun swiftc -swift-version 5 -parse-as-library -I "$output" -L "$output" -lSwiftSoup \
    -target "$(uname -m)-apple-macosx13.0" \
    -I Sources/CXPath -Xcc -I"$(xcrun --show-sdk-path)/usr/include/libxml2" \
    -module-cache-path "$output/module-cache" \
    "${regex_flags[@]}" Sources/LegadoImport/*.swift Sources/LegadoReader/*.swift Sources/ReaderProbe/main.swift \
    -Xlinker -rpath -Xlinker "$output" -o "$output/reader-probe"
"$output/reader-probe" "$@"
