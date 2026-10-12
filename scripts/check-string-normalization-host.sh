#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/android-regex-flags.sh
output="$PWD/.tmp/string-normalization-host"
mkdir -p "$output"
python3 - <<'PY'
from pathlib import Path
import hashlib, json
directory = Path('Tests/ReaderTests')
item = json.loads((directory / 'NormalizationReference.lock.json').read_text())['data']
data = (directory / item['file']).read_bytes()
if len(data) != item['size'] or hashlib.sha256(data).hexdigest() != item['sha256']:
    raise SystemExit('Official normalization data checksum/size mismatch')
PY
xcrun clang++ -std=c++17 -O2 -I Sources/CAndroidRegex \
    Tests/ReaderTests/NativeNormalizationConformance.cpp \
    -L "$regex_build" -lYueduRegex -L "$regex_build/lib" \
    -licui18n_yuedu -licuuc_yuedu -licudata_yuedu \
    -o "$output/native-conformance"
"$output/native-conformance" Tests/ReaderTests/NormalizationTest-16.0.0.txt
