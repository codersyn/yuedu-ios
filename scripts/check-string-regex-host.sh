#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/android-regex-flags.sh
output="$PWD/.tmp/string-regex-host"
mkdir -p "$output/module-cache"
xcrun swiftc -swift-version 5 -O -parse-as-library -D STRING_REGEX_HOST_CHECK \
    -module-cache-path "$output/module-cache" "${regex_flags[@]}" \
    Sources/LegadoReader/ScriptStringCase.swift Sources/LegadoReader/ScriptStringWhitespace.swift \
    Sources/LegadoReader/ScriptStringArrays.swift Sources/LegadoReader/ScriptAndroidRegex.swift \
    Sources/LegadoReader/ScriptStringNormalization.swift Sources/LegadoReader/ScriptJavaTypes.swift Tests/ReaderTests/StringRegexChecks.swift \
    Tests/ReaderTests/StringSplitChecks.swift Tests/ReaderTests/StringRegexHostChecks.swift \
    -o "$output/checks"
"$output/checks"
