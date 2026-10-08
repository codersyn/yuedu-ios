#!/bin/bash
# Source after changing to the repository root. No task cache is a runtime input.
regex_build="$(python3 scripts/build-android-regex.py --target "${regex_target:-mac}")"
regex_flags=(-I Sources/CAndroidRegex -L "$regex_build" -lYueduRegex
    -L "$regex_build/lib" -licui18n_yuedu -licuuc_yuedu -licudata_yuedu -lc++)
