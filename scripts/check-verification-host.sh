#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output="$PWD/.tmp/verification-host-checks"
mkdir -p "$output/module-cache"
xcrun swiftc -swift-version 5 -parse-as-library -D VERIFICATION_HOST_CHECK \
    -module-cache-path "$output/module-cache" Sources/LegadoImport/*.swift \
    Sources/LegadoReader/ReaderInteraction.swift Sources/LegadoReader/ReaderVerification.swift \
    Tests/ReaderTests/VerificationChecks.swift Tests/ReaderTests/VerificationHostChecks.swift \
    -o "$output/verification-host-checks"
"$output/verification-host-checks"
