#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/android-regex-flags.sh
output="$PWD/.tmp/url-host-checks"
mkdir -p "$output/module-cache"
xcrun swiftc -swift-version 5 -parse-as-library -D URL_HOST_CHECK -module-cache-path "$output/module-cache" \
    Sources/LegadoReader/ReaderError.swift Sources/LegadoReader/ReaderChapterNumber.swift Sources/LegadoReader/ReaderSourceURL.swift Sources/LegadoReader/ScriptStringCase.swift Sources/LegadoReader/ScriptStringWhitespace.swift Sources/LegadoReader/ScriptStringArrays.swift "${regex_flags[@]}" Sources/LegadoReader/ScriptAndroidRegex.swift Sources/LegadoReader/ScriptStringNormalization.swift Sources/LegadoReader/ScriptJavaTypes.swift \
    Tests/ReaderTests/URLChecks.swift Tests/ReaderTests/URLHostChecks.swift -o "$output/url-host-checks"
"$output/url-host-checks"
