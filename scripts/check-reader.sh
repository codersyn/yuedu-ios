#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/android-regex-flags.sh
output="$PWD/.tmp/reader-tests"
mkdir -p "$output/module-cache"
xcrun swiftc -swift-version 5 -O -parse-as-library -emit-library -emit-module -module-name SwiftSoup \
    -target "$(uname -m)-apple-macosx13.0" \
    -module-cache-path "$output/module-cache" Vendor/SwiftSoup/Sources/*.swift \
    -o "$output/libSwiftSoup.dylib" -emit-module-path "$output/SwiftSoup.swiftmodule"
xcrun swiftc -swift-version 5 -O -parse-as-library -I "$output" -L "$output" -lSwiftSoup \
    -target "$(uname -m)-apple-macosx13.0" \
    -I Sources/CXPath -Xcc -I"$(xcrun --show-sdk-path)/usr/include/libxml2" \
    -module-cache-path "$output/module-cache" -module-name ReaderChecks \
    "${regex_flags[@]}" Sources/LegadoImport/*.swift Sources/LegadoReader/*.swift Tests/ReaderTests/*.swift \
    -Xlinker -rpath -Xlinker "$output" -o "$output/reader-checks"
mkdir -p "$output/ChineseTransfer"
cp Vendor/ChineseTransfer/{s2t.txt,t2s.txt,LICENSE,NOTICE.md} "$output/ChineseTransfer/"
mkdir -p "$output/RuleParser"
cp Vendor/JSRuleParser/{acorn.js,LICENSE,NOTICE.md} "$output/RuleParser/"
"$output/reader-checks"
bash scripts/check-string-normalization-host.sh
python3 scripts/check-webkit.py
