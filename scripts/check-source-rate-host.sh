#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output="$PWD/.tmp/source-rate-host-checks"
mkdir -p "$output/module-cache"
xcrun swiftc -swift-version 5 -parse-as-library -D SOURCE_RATE_HOST_CHECK \
    -module-cache-path "$output/module-cache" \
    Sources/LegadoReader/SourceRateLimiter.swift Tests/ReaderTests/SourceRateChecks.swift \
    Tests/ReaderTests/SourceRateHostChecks.swift -o "$output/source-rate-host-checks"
"$output/source-rate-host-checks"
