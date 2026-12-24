#!/bin/bash
# With no tag, exercise the same packaging and extraction locally, ad hoc.
set -euo pipefail
cd "$(dirname "$0")/.."
tag=${1:-}
if [[ -n $tag ]]; then
    ./scripts/check-tag.sh "$tag"
    export OCCULTER_VERSION=${tag#v}
    export OCCULTER_BUILD=$((120 + ${GITHUB_RUN_NUMBER:?}))
    export OCCULTER_SIGN_IDENTITY='Developer ID Application: Judy Byron (RBC9EP7948)'
    export OCCULTER_DISTRIBUTION=1
    xcrun notarytool history --keychain-profile lune-notary >/dev/null
fi

mkdir -p build
work=$(mktemp -d "$PWD/build/package.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/zips"
for arch in arm64 x86_64; do
    dir="$work/$arch"
    app="$dir/Occulter.app"
    OCCULTER_ARCH="$arch" OCCULTER_OUTPUT="$dir" ./scripts/build.sh
    version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
    if [[ -n $tag ]]; then
        test "v$version" = "$tag"
        ditto -c -k --keepParent "$app" "$dir/submit.zip"
        xcrun notarytool submit "$dir/submit.zip" --keychain-profile lune-notary --wait --timeout 20m
        xcrun stapler staple "$app"
    fi
    zip="$work/zips/Occulter-$version-$arch.zip"
    ditto -c -k --keepParent "$app" "$zip"
    ditto -x -k "$zip" "$dir/check"
    app="$dir/check/Occulter.app"
    codesign --verify --deep --strict "$app"
    for file in MacOS/Occulter Helpers/occulter; do
        test "$(lipo -archs "$app/Contents/$file")" = "$arch"
    done
    test -s "$app/Contents/Resources/Metadata.appintents/extract.actionsdata"
    "$app/Contents/Helpers/occulter" --help
    if [[ -n $tag ]]; then
        xcrun stapler validate "$app"
        spctl --assess --type execute --verbose "$app"
    fi
done
(cd "$work/zips" && shasum -a 256 *.zip > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
mkdir -p build/release
mv "$work/zips/"* build/release/
