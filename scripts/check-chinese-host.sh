#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/android-regex-flags.sh
output="$PWD/.tmp/chinese-host-checks"
mkdir -p "$output/module-cache" "$output/ChineseTransfer"
cp Vendor/ChineseTransfer/{s2t.txt,t2s.txt,LICENSE,NOTICE.md} "$output/ChineseTransfer/"
xcrun swiftc -swift-version 5 -parse-as-library -D CHINESE_HOST_CHECK -module-cache-path "$output/module-cache" \
    Sources/LegadoReader/ReaderError.swift Sources/LegadoReader/ReaderChinese.swift Sources/LegadoReader/ScriptStringCase.swift Sources/LegadoReader/ScriptStringWhitespace.swift Sources/LegadoReader/ScriptStringArrays.swift "${regex_flags[@]}" Sources/LegadoReader/ScriptAndroidRegex.swift Sources/LegadoReader/ScriptStringNormalization.swift Sources/LegadoReader/ScriptJavaTypes.swift \
    Tests/ReaderTests/ChineseChecks.swift Tests/ReaderTests/ChineseHostChecks.swift -o "$output/chinese-host-checks"
"$output/chinese-host-checks"
mkdir -p "$output/no-resources"
cp "$output/chinese-host-checks" "$output/no-resources/chinese-host-checks"
"$output/no-resources/chinese-host-checks" --missing-resources
