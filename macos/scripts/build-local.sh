#!/bin/bash
set -euo pipefail

usage() { echo "Usage: $0 [--all-architectures] [output-directory]"; }
all_architectures=false
if [[ ${1:-} == --all-architectures ]]; then
    all_architectures=true
    shift
fi
if [[ ${1:-} == --help ]]; then usage; exit 0; fi
if [[ $# -gt 1 || ${1:-} == -* ]]; then usage >&2; exit 2; fi

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
configuration="$project_dir/Configuration"
output_dir="${1:-$project_dir/build/local}"
# Sandbox exceptions are relative to the account running the downloaded app.
snapshot_directory="/Library/Application Support/Crid Next Widget"
snapshot_file="$snapshot_directory/active.json"
mkdir -p "$output_dir"
output_dir="$(cd "$output_dir" && pwd)"
staging="$(mktemp -d "$output_dir/.crid-build.XXXXXX")"
trap 'rm -rf "$staging"' EXIT

setting() {
    awk -v name="$1" '$1 == name && $2 == "=" { print $3; exit }' "$configuration/CridNext.xcconfig"
}

minimum_os="$(setting MACOSX_DEPLOYMENT_TARGET)"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
host_arch="$(uname -m)"
architectures=("$host_arch")
if $all_architectures; then architectures=(arm64 x86_64); fi
swift_options=(
    -sdk "$sdk"
    -file-prefix-map "$project_dir=macos"
    -file-prefix-map "$staging=build"
    -module-cache-path "$output_dir/ModuleCache"
    -swift-version 6
    -parse-as-library
    -whole-module-optimization
    -Osize
    -Xlinker -dead_strip
)

compile_target() {
    local source_directory="$1" executable="$2" source arch
    shift 2
    local sources=()
    local directories=("$source_directory" "$project_dir/Shared")
    if [[ "$source_directory" == "$project_dir/App" ]]; then
        directories+=("$project_dir/Import" "$project_dir/Paging")
        # Some standalone toolchains ship the 27 SDK without SwiftUIMacros.
        # Use SwiftUI's State property wrapper only for that local build.
        local probe="$staging/StateProbe.swift"
        printf '%s\n' 'import SwiftUI' 'struct Probe { @State var value = false }' > "$probe"
        if ! xcrun --sdk macosx swiftc "${swift_options[@]}" -target "$host_arch-apple-macos$minimum_os" -typecheck "$probe" 2>"$staging/probe.log" &&
           grep -q "plugin for module 'SwiftUIMacros' not found" "$staging/probe.log"; then
            mkdir "$staging/App"
            printf '%s\n' 'import SwiftUI' 'typealias LocalState<Value> = SwiftUI.State<Value>' > "$staging/App/LocalState.swift"
            for source in "$source_directory"/*.swift; do
                sed 's/@State /@LocalState /g' "$source" > "$staging/App/${source##*/}"
            done
            directories[0]="$staging/App"
        fi
    fi
    while IFS= read -r -d '' source; do
        sources+=("$source")
    done < <(find "${directories[@]}" -type f -name '*.swift' -print0)

    for arch in "${architectures[@]}"; do
        local options=("${swift_options[@]}" -target "$arch-apple-macos$minimum_os" -module-name "$executable")
        if [[ "$arch" == arm64 ]]; then options+=(-lto=llvm-thin); fi
        if [[ "$arch" != arm64 ]] || ! xcrun --sdk macosx swiftc "${options[@]}" \
            -Xlinker -mllvm -Xlinker -homogeneous-prolog-epilog "$@" "${sources[@]}" -o "$staging/$executable-$arch"; then
            xcrun --sdk macosx swiftc "${options[@]}" "$@" "${sources[@]}" -o "$staging/$executable-$arch"
        fi
        xcrun --sdk macosx strip -x -N "$staging/$executable-$arch"
        xcrun --sdk macosx dyld_info -validate_only "$staging/$executable-$arch" >/dev/null
    done
}

copy_localizations() {
    local source_directory="$1" resources="$2" localization
    while IFS= read -r -d '' localization; do
        mkdir -p "$resources"
        ditto "$localization" "$resources/${localization##*/}"
    done < <(find "$source_directory" -type d -name '*.lproj' -prune -print0)
}

write_standalone_info() {
    local template="$1" info="$2" executable_name="$3" bundle_id="$4"
    cp "$template" "$info"
    plutil -replace CFBundleIdentifier -string "$bundle_id" "$info"
    plutil -replace CFBundleExecutable -string "$executable_name" "$info"
    plutil -replace CFBundleShortVersionString -string "$(setting MARKETING_VERSION)" "$info"
    plutil -replace CFBundleVersion -string "$(setting CURRENT_PROJECT_VERSION)" "$info"
    plutil -replace LSMinimumSystemVersion -string "$minimum_os" "$info"
    plutil -insert CFBundleSupportedPlatforms -json '["MacOSX"]' "$info"
    plutil -remove CridNextAppGroup "$info"
    plutil -insert CridNextLocalWidgetSnapshot -string "$snapshot_file" "$info"
}

sign_standalone_bundle() {
    local template="$1" bundle="$2" entitlements="$3" access="$4" path="$5"
    local scope_key="com\\.apple\\.security\\.temporary-exception\\.files\\.home-relative-path\\.$access"
    cp "$template" "$entitlements"
    /usr/libexec/PlistBuddy -c 'Delete :com.apple.security.application-groups' "$entitlements"
    plutil -insert "$scope_key" -json '[]' "$entitlements"
    plutil -insert "$scope_key.0" -string "$path" "$entitlements"
    codesign --force --sign - --options runtime --entitlements "$entitlements" "$bundle"
}

place_executable() {
    local arch="$1" path="$2" name="${2##*/}"
    if [[ "$arch" == universal ]]; then
        xcrun lipo -create "$staging/$name-arm64" "$staging/$name-x86_64" -output "$path"
    else
        cp "$staging/$name-$arch" "$path"
    fi
    chmod 755 "$path"
}

assemble_bundle() {
    local arch="$1" destination="$2" bundle_name="Crid Next.app"
    local app="$staging/$arch/$bundle_name/Contents"
    local widgets="$app/PlugIns/CridNextWidgets.appex/Contents"
    mkdir -p "$app/MacOS" "$app/Resources" "$widgets/MacOS" "$widgets/Resources" "$destination"
    place_executable "$arch" "$app/MacOS/CridNext"
    place_executable "$arch" "$widgets/MacOS/CridNextWidgets"
    cp "$project_dir/../LICENSE" "$app/Resources/LICENSE"
    cp "$configuration/AppIcon.icns" "$app/Resources/AppIcon.icns"
    copy_localizations "$project_dir/App" "$app/Resources"
    copy_localizations "$project_dir/Widgets" "$widgets/Resources"
    cp "$project_dir/Widgets/CridNextWidget.icns" "$widgets/Resources/CridNextWidget.icns"
    write_standalone_info "$configuration/AppInfo.plist" "$app/Info.plist" CridNext cn.crid.next.macos
    write_standalone_info "$configuration/WidgetsInfo.plist" "$widgets/Info.plist" CridNextWidgets cn.crid.next.macos.widgets
    # A release checkout may have a restrictive umask. Normalize only staged bundle resources.
    find "$app/Resources" "$widgets/Resources" -type d -exec chmod 755 {} +
    find "$app/Resources" "$widgets/Resources" -type f -exec chmod 644 {} +
    chmod 644 "$app/Info.plist" "$widgets/Info.plist"
    sign_standalone_bundle "$configuration/Widgets.entitlements" "${widgets%/Contents}" "$staging/widgets.entitlements" read-only "$snapshot_file"
    sign_standalone_bundle "$configuration/App.entitlements" "${app%/Contents}" "$staging/app.entitlements" read-write "$snapshot_directory/"
    codesign --verify --all-architectures --strict --deep "${app%/Contents}"
    rm -rf "$destination/$bundle_name"
    mv "${app%/Contents}" "$destination/$bundle_name"
    printf '%s\n' "$destination/$bundle_name"
}

compile_target "$project_dir/App" CridNext
compile_target "$project_dir/Widgets" CridNextWidgets \
    -application-extension -Xlinker -e -Xlinker _NSExtensionMain
if $all_architectures; then
    for arch in arm64 x86_64 universal; do assemble_bundle "$arch" "$output_dir/$arch"; done
else
    assemble_bundle "$host_arch" "$output_dir"
fi
