#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p .tmp/ios-package-check
swift package --cache-path .tmp/ios-package-check/cache \
    --scratch-path .tmp/ios-package-check/scratch dump-package > .tmp/ios-package-check/manifest.json

output="$PWD/build/ios"
app="$output/Payload/Yuedu.app"
rm -rf "$app"
mkdir -p "$app" "$output/module-cache"

sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
target="arm64-apple-ios16.0"

swiftsoup_sources=()
while IFS= read -r line; do swiftsoup_sources+=("$line"); done < <(find Vendor/SwiftSoup/Sources -name '*.swift' | sort)
xcrun --sdk iphoneos swiftc -sdk "$sdk" -target "$target" \
    -swift-version 5 -O -parse-as-library -emit-library -static -emit-module -module-name SwiftSoup \
    -module-cache-path "$output/module-cache" "${swiftsoup_sources[@]}" \
    -o "$output/libSwiftSoup.a" -emit-module-path "$output/SwiftSoup.swiftmodule"

import_sources=()
while IFS= read -r line; do import_sources+=("$line"); done < <(find Sources/LegadoImport -name '*.swift' | sort)
xcrun --sdk iphoneos swiftc -sdk "$sdk" -target "$target" \
    -swift-version 5 -O -parse-as-library -emit-library -static -emit-module -module-name LegadoImport \
    -module-cache-path "$output/module-cache" "${import_sources[@]}" \
    -o "$output/libLegadoImport.a" -emit-module-path "$output/LegadoImport.swiftmodule"

reader_sources=()
while IFS= read -r line; do reader_sources+=("$line"); done < <(find Sources/LegadoReader -name '*.swift' | sort)
xcrun --sdk iphoneos swiftc -sdk "$sdk" -target "$target" \
    -swift-version 5 -O -parse-as-library -emit-library -static -emit-module -module-name LegadoReader \
    -module-cache-path "$output/module-cache" \
    -I "$output" -L "$output" -lSwiftSoup -lLegadoImport \
    -I Sources/CXPath -Xcc -I"$sdk/usr/include/libxml2" \
    "${reader_sources[@]}" \
    -o "$output/libLegadoReader.a" -emit-module-path "$output/LegadoReader.swiftmodule"

core_sources=()
while IFS= read -r line; do core_sources+=("$line"); done < <(find Sources/YueduCore -name '*.swift' | sort)
xcrun --sdk iphoneos swiftc -sdk "$sdk" -target "$target" \
    -swift-version 5 -O -parse-as-library -emit-library -static -emit-module -module-name YueduCore \
    -module-cache-path "$output/module-cache" \
    -I "$output" -L "$output" -lLegadoImport -lLegadoReader \
    -I Sources/CXPath -Xcc -I"$sdk/usr/include/libxml2" \
    "${core_sources[@]}" \
    -o "$output/libYueduCore.a" -emit-module-path "$output/YueduCore.swiftmodule"

app_sources=()
while IFS= read -r line; do app_sources+=("$line"); done < <(find App -name '*.swift' | sort)
xcrun --sdk iphoneos swiftc -sdk "$sdk" -target "$target" \
    -swift-version 5 -O -parse-as-library -module-name Yuedu \
    -module-cache-path "$output/module-cache" \
    -I "$output" -L "$output" -lYueduCore -lLegadoReader -lLegadoImport -lSwiftSoup -lxml2 \
    -I Sources/CXPath -Xcc -I"$sdk/usr/include/libxml2" \
    "${app_sources[@]}" \
    -Xlinker -rpath -Xlinker @executable_path/Frameworks -o "$app/Yuedu"

cp App/Info.plist "$app/Info.plist"
cp Vendor/SwiftSoup/LICENSE "$app/SwiftSoup-LICENSE.txt"
mkdir -p "$app/ChineseTransfer"
cp Vendor/ChineseTransfer/{s2t.txt,t2s.txt,LICENSE,NOTICE.md} "$app/ChineseTransfer/"
mkdir -p "$app/RuleParser"
cp Vendor/JSRuleParser/{acorn.js,LICENSE,NOTICE.md} "$app/RuleParser/"
plutil -lint "$app/Info.plist"
# No signing identity or account is used. This package needs signing before installation.
(cd "$output" && /usr/bin/ditto -c -k --keepParent Payload Yuedu-unsigned.ipa)
echo "Unsigned package: $output/Yuedu-unsigned.ipa"
