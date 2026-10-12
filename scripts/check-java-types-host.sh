#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/android-regex-flags.sh
output="$PWD/.tmp/java-types-host-checks"
mkdir -p "$output/module-cache"
xcrun swiftc -swift-version 5 -parse-as-library -D JAVA_TYPES_HOST_CHECK \
    -module-cache-path "$output/module-cache" \
    Sources/LegadoReader/ReaderCharset.swift Sources/LegadoReader/ScriptBytes.swift Sources/LegadoReader/ScriptCodecs.swift \
    Sources/LegadoReader/ScriptUtilities.swift Sources/LegadoReader/ScriptDigests.swift \
    Sources/LegadoReader/ScriptCrypto.swift Sources/LegadoReader/ScriptHutoolCipher.swift Sources/LegadoReader/ScriptJavaCipher.swift Sources/LegadoReader/ScriptJavaRSACipher.swift Sources/LegadoReader/ScriptJavaParameters.swift Sources/LegadoReader/ScriptOAEPParameters.swift Sources/LegadoReader/ScriptJavaDigest.swift Sources/LegadoReader/ScriptJavaSignature.swift \
    Sources/LegadoReader/ScriptStringCase.swift Sources/LegadoReader/ScriptStringWhitespace.swift Sources/LegadoReader/ScriptStringArrays.swift "${regex_flags[@]}" Sources/LegadoReader/ScriptAndroidRegex.swift Sources/LegadoReader/ScriptStringNormalization.swift Sources/LegadoReader/ScriptJavaTypes.swift Sources/LegadoReader/ScriptJavaTypesSession.swift \
    Sources/LegadoReader/ScriptRSA.swift Sources/LegadoReader/ScriptECSign.swift \
    Tests/ReaderTests/CryptoHostChecks.swift Tests/ReaderTests/JavaTypesChecks.swift Tests/ReaderTests/StringCaseChecks.swift Tests/ReaderTests/StringSpaceChecks.swift Tests/ReaderTests/StringArrayChecks.swift Tests/ReaderTests/StringSplitChecks.swift Tests/ReaderTests/StringRegexChecks.swift \
    Tests/ReaderTests/JavaAccessChecks.swift Tests/ReaderTests/KeyObjectChecks.swift Tests/ReaderTests/ClassObjectChecks.swift Tests/ReaderTests/ProxyObjectChecks.swift Tests/ReaderTests/BrandObjectChecks.swift Tests/ReaderTests/StringNormalizationChecks.swift Tests/ReaderTests/JavaTypesHostChecks.swift -o "$output/java-types-host-checks"
"$output/java-types-host-checks" "$output/native-oaep-cases.json"
