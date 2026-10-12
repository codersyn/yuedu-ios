#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/android-regex-flags.sh
output="$PWD/.tmp/font-host-checks"
mkdir -p "$output/module-cache"
xcrun swiftc -swift-version 5 -parse-as-library -D FONT_HOST_CHECK -module-cache-path "$output/module-cache" \
    Sources/LegadoReader/ReaderError.swift Sources/LegadoReader/ReaderCharset.swift Sources/LegadoReader/ScriptCodecs.swift Sources/LegadoReader/ScriptBytes.swift Sources/LegadoReader/FontIntegerMap.swift Sources/LegadoReader/ReaderFont.swift Sources/LegadoReader/ScriptFontHost.swift Sources/LegadoReader/ScriptStringCase.swift Sources/LegadoReader/ScriptStringWhitespace.swift Sources/LegadoReader/ScriptStringArrays.swift "${regex_flags[@]}" Sources/LegadoReader/ScriptAndroidRegex.swift Sources/LegadoReader/ScriptStringNormalization.swift Sources/LegadoReader/ScriptJavaTypes.swift \
    Tests/ReaderTests/FontChecks.swift Tests/ReaderTests/FontBridgeChecks.swift Tests/ReaderTests/FontHostChecks.swift -o "$output/font-host-checks"
"$output/font-host-checks"
