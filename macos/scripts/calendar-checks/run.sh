#!/bin/bash
set -euo pipefail
root="$(cd "${1:-$PWD}" && pwd)"
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d "${TMPDIR:-/private/tmp}/crid-eventkit-test.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
cd "$root"
options=(-sdk "$(xcrun --sdk macosx --show-sdk-path)" -target "$(uname -m)-apple-macos26.0"
    -module-cache-path "${CLANG_MODULE_CACHE_PATH:-$work/ModuleCache}" -swift-version 6
    -parse-as-library -warnings-as-errors -whole-module-optimization -Osize)

# Compile for the actual SDK without loading or invoking the resulting dynamic library.
xcrun swiftc "${options[@]}" macos/Shared/*.swift macos/App/{HolidayEventStore,CourseEventWriter}.swift \
    -emit-library -o "$work/SDKCheck.dylib"
echo "PASS native SDK build (compile and link only)"

# The only executed binary uses in-memory substitutes for EventKit objects.
for file in HolidayEventStore CourseEventWriter; do
    sed '/^import EventKit$/d' "macos/App/$file.swift" > "$work/$file.swift"
done
xcrun swiftc "${options[@]}" macos/Shared/*.swift "$work"/*.swift "$here"/{MockEventKit,Checks}.swift \
    -o "$work/Checks"
libraries="$(xcrun otool -L "$work/Checks")"
if [[ "$libraries" == *"EventKit.framework"* ]]; then
    echo "Refusing to run a test binary linked to EventKit." >&2
    exit 1
fi
"$work/Checks"
