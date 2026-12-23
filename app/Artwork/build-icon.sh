#!/bin/sh
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/occulter-icon.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
clang -O3 -fobjc-arc -framework Cocoa Icon.m -o "$tmp/render"
setdir="$tmp/Occulter.iconset"
mkdir "$setdir"
for n in 16 32 128 256 512; do
    "$tmp/render" "$n" 0 "$setdir/icon_${n}x${n}.png"
    "$tmp/render" "$((n*2))" 0 "$setdir/icon_${n}x${n}@2x.png"
done
iconutil -c icns "$setdir" -o ../../build/Occulter.icns
cp "$setdir/icon_512x512@2x.png" ../../build/Occulter.png
