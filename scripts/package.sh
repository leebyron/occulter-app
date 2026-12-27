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
. ./scripts/sparkle.sh
account=com.leebyron.occulter
if [[ -n $tag ]]; then
    signing=(--account "$account")
    public=$("$sparkle/bin/generate_keys" --account "$account" -p)
else
    # Exercise the signer without needing access to the release Keychain.
    openssl rand -base64 32 > "$work/test-key"
    signing=(--ed-key-file "$work/test-key")
fi
signer="$sparkle/bin/sign_update"
for arch in arm64 x86_64; do
    dir="$work/$arch"
    app="$dir/Occulter.app"
    OCCULTER_ARCH="$arch" OCCULTER_OUTPUT="$dir" ./scripts/build.sh
    version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
    plist="$app/Contents/Info.plist"
    build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")
    feed="appcast-$arch.xml"
    releases=https://github.com/leebyron/occulter-app/releases
    test "$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$plist")" = "$releases/latest/download/$feed"
    if [[ -n $tag ]]; then
        test "$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$plist")" = "$public"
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
    # Sign the final bytes, after stapling and extraction checks.
    signature=$("$signer" "${signing[@]}" -p "$zip")
    "$signer" "${signing[@]}" --verify "$zip" "$signature"
    length=$(/usr/bin/stat -f %z "$zip")
    xml="$work/zips/$feed"
    cat > "$xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Occulter</title>
    <item>
      <title>Occulter $version</title>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <enclosure url="$releases/download/v$version/${zip##*/}" length="$length"
                 type="application/octet-stream" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
    "$signer" "${signing[@]}" "$xml"
    "$signer" "${signing[@]}" --verify "$xml"
    test "$(xmllint --xpath 'string(/rss/channel/item/enclosure/@length)' "$xml")" -eq "$(wc -c < "$zip")"
    test "$(xmllint --xpath 'string(/rss/channel/item/enclosure/@url)' "$xml")" = "$releases/download/v$version/${zip##*/}"
done
(cd "$work/zips" && shasum -a 256 *.zip > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
mkdir -p build/release
mv "$work/zips/"* build/release/
