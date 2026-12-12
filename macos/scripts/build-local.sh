#!/bin/bash
set -euo pipefail

if [[ $# -gt 1 || ${1:-} == --help ]]; then
    echo "Usage: $0 [output-directory]"
    [[ $# -le 1 ]]
    exit
fi

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
configuration="$project_dir/Configuration"
output_dir="${1:-$project_dir/build/local}"
snapshot_directory="$HOME/Library/Application Support/Crid Next Widget"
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
architecture="$(uname -m)"
target="$architecture-apple-macos$minimum_os"
swift_options=(
    -sdk "$sdk"
    -target "$target"
    -module-cache-path "$output_dir/ModuleCache"
    -swift-version 6
    -parse-as-library
    -whole-module-optimization
    -Osize
    -Xlinker -dead_strip
)
if [[ "$architecture" == arm64 ]]; then
    swift_options+=(-lto=llvm-thin)
fi

compile_target() {
    local source_directory="$1" executable="$2" source
    shift 2
    local sources=()
    local directories=("$source_directory" "$project_dir/Shared")
    if [[ "$source_directory" == "$project_dir/App" ]]; then
        directories+=("$project_dir/Import" "$project_dir/Paging")
    fi
    while IFS= read -r -d '' source; do
        sources+=("$source")
    done < <(find "${directories[@]}" -type f -name '*.swift' -print0)

    local options=("${swift_options[@]}" -module-name "${executable##*/}" "$@")
    # On arm64, fold identical function entry and exit sequences during LTO.
    # This LLVM option is toolchain-dependent. Keep the normal link available.
    if [[ "$architecture" != arm64 ]] ||
       ! xcrun --sdk macosx swiftc "${options[@]}" -Xlinker -mllvm -Xlinker -homogeneous-prolog-epilog \
           "${sources[@]}" -o "$executable"; then
        xcrun --sdk macosx swiftc "${options[@]}" "${sources[@]}" -o "$executable"
    fi
    # dyld uses chained fixups and the exports trie on our deployment targets.
    # Drop the redundant nlist table before signing, keeping Swift metadata intact.
    xcrun --sdk macosx strip -x -N "$executable"
    xcrun --sdk macosx dyld_info -validate_only "$executable" >/dev/null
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
    local scope_key="com\\.apple\\.security\\.temporary-exception\\.files\\.absolute-path\\.$access"
    cp "$template" "$entitlements"
    /usr/libexec/PlistBuddy -c 'Delete :com.apple.security.application-groups' "$entitlements"
    plutil -insert "$scope_key" -json '[]' "$entitlements"
    plutil -insert "$scope_key.0" -string "$path" "$entitlements"
    codesign --force --sign - --options runtime --entitlements "$entitlements" "$bundle"
}

bundle_name="Crid Next.app"
app="$staging/$bundle_name/Contents"
widgets="$app/PlugIns/CridNextWidgets.appex/Contents"
mkdir -p "$app/MacOS" "$app/Resources" "$widgets/MacOS" "$widgets/Resources"

compile_target "$project_dir/App" "$app/MacOS/CridNext"
# WidgetKit uses the macOS app-extension entry point when chronod starts the service.
compile_target "$project_dir/Widgets" "$widgets/MacOS/CridNextWidgets" \
    -D CRID_WIDGET -application-extension -Xlinker -e -Xlinker _NSExtensionMain
cp "$project_dir/../LICENSE" "$app/Resources/LICENSE"
icon_file="$(plutil -extract CFBundleIconFile raw "$configuration/AppInfo.plist")"
cp "$configuration/$icon_file" "$app/Resources/$icon_file"
widget_icon="$(plutil -extract CFBundleIconFile raw "$configuration/WidgetsInfo.plist")"
cp "$project_dir/Widgets/$widget_icon" "$widgets/Resources/$widget_icon"
copy_localizations "$project_dir/App" "$app/Resources"
copy_localizations "$project_dir/Widgets" "$widgets/Resources"
write_standalone_info "$configuration/AppInfo.plist" "$app/Info.plist" CridNext cn.crid.next.macos
write_standalone_info "$configuration/WidgetsInfo.plist" "$widgets/Info.plist" CridNextWidgets cn.crid.next.macos.widgets
sign_standalone_bundle "$configuration/Widgets.entitlements" "${widgets%/Contents}" "$staging/widgets.entitlements" read-only "$snapshot_file"
sign_standalone_bundle "$configuration/App.entitlements" "${app%/Contents}" "$staging/app.entitlements" read-write "$snapshot_directory/"
codesign --verify --strict --deep "${app%/Contents}"

rm -rf "$output_dir/$bundle_name"
mv "${app%/Contents}" "$output_dir/$bundle_name"
printf '%s\n' "$output_dir/$bundle_name"
