#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/android-regex-flags.sh
output="$PWD/.tmp/html-format-host-checks"
mkdir -p "$output/module-cache"
xcrun swiftc -swift-version 5 -parse-as-library -D HTML_FORMAT_HOST_CHECK -module-cache-path "$output/module-cache" \
    Sources/LegadoReader/ReaderError.swift Sources/LegadoReader/ReaderHTMLFormat.swift Sources/LegadoReader/ScriptStringCase.swift Sources/LegadoReader/ScriptStringWhitespace.swift Sources/LegadoReader/ScriptStringArrays.swift "${regex_flags[@]}" Sources/LegadoReader/ScriptAndroidRegex.swift Sources/LegadoReader/ScriptStringNormalization.swift Sources/LegadoReader/ScriptJavaTypes.swift \
    Tests/ReaderTests/HTMLFormatChecks.swift Tests/ReaderTests/HTMLFormatHostChecks.swift -o "$output/html-format-host-checks"
"$output/html-format-host-checks"
