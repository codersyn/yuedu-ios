#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
regex_target=ios
source scripts/android-regex-flags.sh
mkdir -p .tmp/ios-package-check
swift package --cache-path .tmp/ios-package-check/cache \
    --scratch-path .tmp/ios-package-check/scratch dump-package > .tmp/ios-package-check/manifest.json
output="$PWD/build/ios"
app="$output/Payload/Yuedu.app"
mkdir -p "$app" "$output/module-cache"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun --sdk iphoneos swiftc -sdk "$sdk" -target arm64-apple-ios16.0 \
    -swift-version 5 -O -parse-as-library -emit-library -static -emit-module -module-name SwiftSoup \
    -module-cache-path "$output/module-cache" Vendor/SwiftSoup/Sources/*.swift \
    -o "$output/libSwiftSoup.a" -emit-module-path "$output/SwiftSoup.swiftmodule"
xcrun --sdk iphoneos swiftc -sdk "$sdk" -target arm64-apple-ios16.0 \
    -swift-version 5 -O -parse-as-library -module-name Yuedu \
    -module-cache-path "$output/module-cache" \
    -I "$output" -L "$output" -lSwiftSoup \
    -I Sources/CXPath -Xcc -I"$sdk/usr/include/libxml2" \
    "${regex_flags[@]}" Sources/LegadoImport/*.swift Sources/LegadoReader/*.swift App/*.swift \
    -Xlinker -rpath -Xlinker @executable_path/Frameworks -o "$app/Yuedu"
cp App/Info.plist "$app/Info.plist"
cp Vendor/SwiftSoup/LICENSE "$app/SwiftSoup-LICENSE.txt"
cp Vendor/ICU/LICENSE "$app/ICU-LICENSE.txt"
mkdir -p "$app/AndroidRegex"
cp Vendor/AndroidRegex/{GPL-2.0-Classpath.txt,Apache-2.0.txt,NOTICE.md} "$app/AndroidRegex/"
mkdir -p "$app/ChineseTransfer"
cp Vendor/ChineseTransfer/{s2t.txt,t2s.txt,LICENSE,NOTICE.md} "$app/ChineseTransfer/"
mkdir -p "$app/RuleParser"
cp Vendor/JSRuleParser/{acorn.js,LICENSE,NOTICE.md} "$app/RuleParser/"
plutil -lint "$app/Info.plist"
# No signing identity or account is used. This package needs signing before installation.
(cd "$output" && /usr/bin/ditto -c -k --keepParent Payload Yuedu-unsigned.ipa)
echo "Unsigned package: $output/Yuedu-unsigned.ipa"
