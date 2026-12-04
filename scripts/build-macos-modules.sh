#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

output="${1:-$PWD/.tmp/reader-tests}"
target="${MACOS_TARGET:-$(uname -m)-apple-macosx13.0}"
sdk="$(xcrun --show-sdk-path)"
testing_flags=()
if [[ "${ENABLE_TESTING:-1}" = "1" ]]; then
    testing_flags=(-enable-testing)
fi

mkdir -p "$output/module-cache"

swiftsoup_sources=()
while IFS= read -r line; do swiftsoup_sources+=("$line"); done < <(find Vendor/SwiftSoup/Sources -name '*.swift' | sort)
xcrun swiftc -swift-version 5 -O -parse-as-library \
    -emit-library -emit-module -module-name SwiftSoup \
    -target "$target" -module-cache-path "$output/module-cache" \
    "${swiftsoup_sources[@]}" \
    -o "$output/libSwiftSoup.dylib" -emit-module-path "$output/SwiftSoup.swiftmodule"

import_sources=()
while IFS= read -r line; do import_sources+=("$line"); done < <(find Sources/LegadoImport -name '*.swift' | sort)
xcrun swiftc -swift-version 5 -O -parse-as-library \
    -emit-library -emit-module -module-name LegadoImport \
    "${testing_flags[@]+"${testing_flags[@]}"}" \
    -target "$target" -module-cache-path "$output/module-cache" \
    "${import_sources[@]}" \
    -o "$output/libLegadoImport.dylib" -emit-module-path "$output/LegadoImport.swiftmodule"

reader_sources=()
while IFS= read -r line; do reader_sources+=("$line"); done < <(find Sources/LegadoReader -name '*.swift' | sort)
xcrun swiftc -swift-version 5 -O -parse-as-library \
    -emit-library -emit-module -module-name LegadoReader \
    "${testing_flags[@]+"${testing_flags[@]}"}" \
    -target "$target" -module-cache-path "$output/module-cache" \
    -I "$output" -L "$output" -lSwiftSoup -lLegadoImport -lxml2 \
    -I Sources/CXPath -Xcc -I"$sdk/usr/include/libxml2" \
    "${reader_sources[@]}" \
    -Xlinker -rpath -Xlinker "$output" \
    -o "$output/libLegadoReader.dylib" -emit-module-path "$output/LegadoReader.swiftmodule"

core_sources=()
while IFS= read -r line; do core_sources+=("$line"); done < <(find Sources/YueduCore -name '*.swift' | sort)
xcrun swiftc -swift-version 5 -O -parse-as-library \
    -emit-library -emit-module -module-name YueduCore \
    "${testing_flags[@]+"${testing_flags[@]}"}" \
    -target "$target" -module-cache-path "$output/module-cache" \
    -I "$output" -L "$output" -lLegadoImport -lLegadoReader \
    -I Sources/CXPath -Xcc -I"$sdk/usr/include/libxml2" \
    "${core_sources[@]}" \
    -Xlinker -rpath -Xlinker "$output" \
    -o "$output/libYueduCore.dylib" -emit-module-path "$output/YueduCore.swiftmodule"

mkdir -p "$output/ChineseTransfer"
cp Vendor/ChineseTransfer/{s2t.txt,t2s.txt,LICENSE,NOTICE.md} "$output/ChineseTransfer/"
mkdir -p "$output/RuleParser"
cp Vendor/JSRuleParser/{acorn.js,LICENSE,NOTICE.md} "$output/RuleParser/"
