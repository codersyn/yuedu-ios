#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
build_dir="$project_root/.tmp/import-tests/direct"
mkdir -p "$build_dir" "$project_root/.tmp/import-tests/module-cache"
cd "$project_root"

# No SDK installation or system configuration changes. This path also works
# with Command Line Tools installations that lack XCTest or SwiftPM modules.
xcrun swiftc -module-cache-path "$project_root/.tmp/import-tests/module-cache" \
    -emit-library -emit-module -module-name LegadoImport \
    Sources/LegadoImport/*.swift \
    -o "$build_dir/libLegadoImport.dylib" \
    -emit-module-path "$build_dir/LegadoImport.swiftmodule"

for target in checks audit; do
    compile_flags=()
    if [ "$target" = checks ]; then
        source_file=Tests/LegadoImportTests/ImportTests.swift
        output_file=import-checks
        compile_flags=(-parse-as-library)
    else
        source_file=Sources/SourceAudit/main.swift
        output_file=source-audit
    fi
    xcrun swiftc -module-cache-path "$project_root/.tmp/import-tests/module-cache" \
        -I "$build_dir" -L "$build_dir" -lLegadoImport \
        ${compile_flags[@]+"${compile_flags[@]}"} "$source_file" -o "$build_dir/$output_file" \
        -Xlinker -rpath -Xlinker "$build_dir"
done

"$build_dir/import-checks"
