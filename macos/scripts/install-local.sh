#!/bin/bash
set -euo pipefail

if [[ $# -gt 0 ]]; then
    echo "Usage: build-local.sh && install-local.sh" >&2
    [[ $# -eq 1 && $1 == --help ]]
    exit
fi

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
product="$project_dir/build/local/Crid Next.app"
plugin="Contents/PlugIns/CridNextWidgets.appex"
lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

info() { /usr/bin/plutil -extract "$2" raw "$1/Contents/Info.plist"; }

verify_product() {
    local bundle="$1" key value
    [[ "$(info "$bundle" CFBundleIdentifier)" == cn.crid.next.macos &&
       "$(info "$bundle/$plugin" CFBundleIdentifier)" == cn.crid.next.macos.widgets ]]
    for key in CFBundleVersion CFBundleShortVersionString; do
        value="$(info "$bundle" "$key")"
        [[ -n "$value" && "$value" == "$(info "$bundle/$plugin" "$key")" ]]
    done
    /usr/bin/codesign --verify --strict --deep "$bundle"
}

[[ -d "$product" ]] || { echo "Build the local app with macos/scripts/build-local.sh first." >&2; exit 1; }
verify_product "$product"
build_identity="$(/usr/bin/stat -f '%d:%i' "$product")"
version="$(info "$product" CFBundleShortVersionString)"

mkdir -p "$HOME/Applications"
applications="$(cd "$HOME/Applications" && pwd -P)"
target="$applications/Crid Next.app"
widget_relative="$plugin/Contents/MacOS/CridNextWidgets"
widget_binary="$target/$widget_relative"
if [[ -e "$target" || -L "$target" ]]; then
    [[ ! -L "$target" && "$(info "$target" CFBundleIdentifier)" == cn.crid.next.macos ]] ||
        { echo "An unexpected item already exists at $target." >&2; exit 1; }
fi

# Hold the install lock while the previously running app and extension hand over.
lock="$applications/.crid-next-install.lock"
/usr/bin/shlock -p "$$" -f "$lock" || { echo "Another Crid Next installation is running." >&2; exit 1; }
stage="$(mktemp -d "$applications/.crid-next-install.XXXXXX")" || { rm -f "$lock"; exit 1; }
placed=false
was_running=false

register_target() {
    "$lsregister" -f "$target" && /usr/bin/pluginkit -a "$target/$plugin"
}

cleanup() {
    local result=$?
    set +e
    if (( result != 0 )); then
        if $placed; then mv "$target" "$stage/rejected.app"; fi
        if [[ -d "$stage/previous" ]]; then
            if [[ ! -e "$target" ]] && mv "$stage/previous" "$target"; then
                retire_old_widgets "$stage/rejected.app/$widget_relative"
                register_target
            else
                echo "Previous app retained at $stage/previous." >&2
                rm -f "$lock"
                return
            fi
        fi
        if $was_running; then /usr/bin/open "$target"; fi
    fi
    rm -rf "$stage"
    rm -f "$lock"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

pids_at() {
    local path="$1" pid
    while read -r pid; do
        if [[ "$(/bin/ps -p "$pid" -o comm= 2>/dev/null)" == "$path" ]]; then echo "$pid"; fi
    done < <(/usr/bin/pgrep -u "$UID" -x "${path##*/}" || true)
}

wait_for_exit() {
    local pid="$1" path="$2" renamed_path="${3:-$2}" attempt current
    for attempt in {1..50}; do
        current="$(/bin/ps -p "$pid" -o comm= 2>/dev/null)" || return 0
        [[ "$current" == "$path" || "$current" == "$renamed_path" ]] || return 0
        sleep 0.1
    done
    echo "The previous ${path##*/} process is still running." >&2
    return 1
}

retire_old_widgets() {
    local renamed_path="$1" pid current
    while read -r pid; do
        current="$(/bin/ps -p "$pid" -o comm= 2>/dev/null)" || continue
        [[ "$current" == "$widget_binary" || "$current" == "$renamed_path" ]] || continue
        # macOS may have already started the new binary at the final path. A
        # mapped executable matches by file identity, even after a bundle rename.
        if /usr/sbin/lsof -a -p "$pid" -d txt -t -- "$widget_binary" >/dev/null 2>&1; then continue; fi
        /bin/kill -TERM "$pid" 2>/dev/null || true
        wait_for_exit "$pid" "$widget_binary" "$renamed_path" || return 1
    done < <(/usr/bin/pgrep -u "$UID" -x CridNextWidgets || true)
}

# An APFS clone would bypass filesystem compression. Stream the local build
# through ditto instead and check all bytes before retiring the running app.
# Never install a partial compressed copy on unsupported volumes.
incoming="$stage/compressed.app"
if ! ( /usr/bin/ditto -c "$product" - | /usr/bin/ditto -x --hfsCompression - "$incoming" ) ||
   ! /usr/bin/diff -qr "$product" "$incoming" >/dev/null ||
   ! /usr/bin/codesign --verify --strict --deep "$incoming"; then
    incoming="$stage/incoming.app"
    /usr/bin/ditto "$product" "$incoming"
fi
verify_product "$incoming"
app_binary="$target/Contents/MacOS/CridNext"
for pid in $(pids_at "$app_binary"); do
    was_running=true
    /usr/bin/osascript -l JavaScript - "$pid" <<'JXA'
ObjC.import("AppKit")
function run(argv) {
    const app = $.NSRunningApplication.runningApplicationWithProcessIdentifier(Number(argv[0]))
    if (app && !app.terminate) throw Error("Crid Next could not quit.")
}
JXA
    wait_for_exit "$pid" "$app_binary"
done

if [[ -d "$target" ]]; then mv "$target" "$stage/previous"; fi
mv "$incoming" "$target"
placed=true

# A WidgetKit extension can outlive its containing app; the old process can
# otherwise keep archiving with the old bundle version after this path is replaced.
retire_old_widgets "$stage/previous/$widget_relative"
register_target
/usr/bin/open "$target" --args --reload-widgets
if [[ "$(/usr/bin/stat -f '%d:%i' "$product" 2>/dev/null || true)" == "$build_identity" ]]; then
    rm -rf "$product"
fi
echo "Installed Crid Next $version at $target."
