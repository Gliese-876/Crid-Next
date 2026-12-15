#!/bin/bash
# Regenerate the static Today images from the interactive scene's three poses.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/crid-cat.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
xcrun clang++ -std=c++20 -O3 -fno-exceptions -framework CoreFoundation \
    -framework CoreGraphics -framework ImageIO scripts/DayOff.cpp -o "$work/cat"
art=App/Artwork.xcassets
render_pose() {
    local image="$1" pose="$2" yaw="$3" elevation="$4" span="$5"
    "$work/cat" "$art/$image.imageset/$image.png" 128 96 "$yaw" "$elevation" "$span" 4 "$pose"
    "$work/cat" "$art/$image.imageset/$image@2x.png" 256 192 "$yaw" "$elevation" "$span" 4 "$pose"
}
render_pose DayOff 0 18 22 4.04
render_pose Tumble 1 17 38 5.42
render_pose Shade 2 8 24 4.06
