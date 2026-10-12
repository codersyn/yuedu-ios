#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/android-regex-flags.sh
output="$PWD/.tmp/chapter-number-host-checks"
mkdir -p "$output/module-cache"
xcrun swiftc -swift-version 5 -parse-as-library -D CHAPTER_NUMBER_HOST_CHECK -module-cache-path "$output/module-cache" \
    Sources/LegadoReader/ReaderError.swift Sources/LegadoReader/ReaderChapterNumber.swift Sources/LegadoReader/ScriptStringCase.swift Sources/LegadoReader/ScriptStringWhitespace.swift Sources/LegadoReader/ScriptStringArrays.swift "${regex_flags[@]}" Sources/LegadoReader/ScriptAndroidRegex.swift Sources/LegadoReader/ScriptStringNormalization.swift Sources/LegadoReader/ScriptJavaTypes.swift \
    Tests/ReaderTests/ChapterNumberChecks.swift Tests/ReaderTests/ChapterNumberHostChecks.swift -o "$output/chapter-number-host-checks"
"$output/chapter-number-host-checks"
