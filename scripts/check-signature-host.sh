#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/android-regex-flags.sh
output="$PWD/.tmp/signature-host-checks"
mkdir -p "$output/module-cache"
xcrun swiftc -swift-version 5 -parse-as-library -D CRYPTO_HOST_CHECK \
    -module-cache-path "$output/module-cache" \
    Sources/LegadoReader/ReaderCharset.swift Sources/LegadoReader/ScriptBytes.swift Sources/LegadoReader/ScriptCodecs.swift \
    Sources/LegadoReader/ScriptUtilities.swift Sources/LegadoReader/ScriptDigests.swift \
    Sources/LegadoReader/ScriptCrypto.swift Sources/LegadoReader/ScriptHutoolCipher.swift Sources/LegadoReader/ScriptJavaCipher.swift Sources/LegadoReader/ScriptJavaRSACipher.swift Sources/LegadoReader/ScriptJavaParameters.swift Sources/LegadoReader/ScriptOAEPParameters.swift Sources/LegadoReader/ScriptJavaDigest.swift Sources/LegadoReader/ScriptJavaSignature.swift Sources/LegadoReader/ScriptRSA.swift \
    Sources/LegadoReader/ScriptECSign.swift Sources/LegadoReader/ScriptStringCase.swift Sources/LegadoReader/ScriptStringWhitespace.swift Sources/LegadoReader/ScriptStringArrays.swift "${regex_flags[@]}" Sources/LegadoReader/ScriptAndroidRegex.swift Sources/LegadoReader/ScriptStringNormalization.swift Sources/LegadoReader/ScriptJavaTypes.swift Sources/LegadoReader/ScriptJavaTypesSession.swift Tests/ReaderTests/SignatureChecks.swift \
    Tests/ReaderTests/SymmetricObjectChecks.swift Tests/ReaderTests/ParametersObjectChecks.swift Tests/ReaderTests/CryptoHostChecks.swift -o "$output/signature-host-checks"
"$output/signature-host-checks" "$output/native-signatures.json"
