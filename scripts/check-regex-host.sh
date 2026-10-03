#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output="$PWD/.tmp/regex-host-checks"
mkdir -p "$output/module-cache"
xcrun swiftc -swift-version 5 -parse-as-library -D REGEX_HOST_CHECK \
    -module-cache-path "$output/module-cache" Sources/LegadoReader/ReaderError.swift \
    Sources/LegadoReader/RuleSyntax.swift Sources/LegadoReader/JavaRegexReplacement.swift \
    Tests/ReaderTests/RegexRuleChecks.swift Tests/ReaderTests/RegexHostChecks.swift \
    -o "$output/regex-host-checks"
"$output/regex-host-checks"
