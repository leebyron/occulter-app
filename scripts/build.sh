#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
arch=${OCCULTER_ARCH:-$(uname -m)}
case "$arch" in arm64|x86_64) ;; *) echo "Unsupported architecture: $arch" >&2; exit 2 ;; esac
version=${OCCULTER_VERSION:-0.120}
./scripts/check-tag.sh "v$version"
out=${OCCULTER_OUTPUT:-build}
app="$out/Occulter.app"

export MACOSX_DEPLOYMENT_TARGET=13.0
mkdir -p "$app"/Contents/Helpers "$app"/Contents/MacOS "$app"/Contents/Resources
sh app/Artwork/build-icon.sh
cp build/Occulter.icns "$app"/Contents/Resources/
cat >"$app"/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Occulter</string>
<key>CFBundleIconFile</key><string>Occulter.icns</string>
<key>CFBundleDisplayName</key><string>Occulter</string>
<key>CFBundleName</key><string>Occulter</string>
<key>CFBundleIdentifier</key><string>com.leebyron.occulter</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>${OCCULTER_BUILD:-120}</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Occulter uses Bluetooth to detect when you walk away with your selected device and hide the screen.</string>
<key>NSAppleEventsUsageDescription</key><string>Occulter asks macOS to confirm when you choose Restart or Shut Down.</string>
<key>LSMinimumSystemVersion</key><string>${MACOSX_DEPLOYMENT_TARGET}</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
# Compile in the main app so actions share the menu's session and authentication state.
tmp=$(mktemp -d "${TMPDIR:-/tmp}/occulter-intents.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
target="$arch-apple-macosx$MACOSX_DEPLOYMENT_TARGET"
clang -target "$target" -Werror=unguarded-availability-new -O2 -fobjc-arc -Wall -Iapp -c app/Occulter.m -o "$tmp/OcculterApp.o"
for source in app/Session/*.m app/Display/*.m app/Authentication/*.m app/Menu/*.m app/Input/*.m app/Automation/*.m app/Settings/*.m; do
    clang -target "$target" -Werror=unguarded-availability-new -O2 -fobjc-arc -Wall -c -Iapp "$source" -o "$tmp/${source##*/}.o"
done
printf '%s\n' '["AppIntent","AppShortcutsProvider","AppEnum","AppEntity","AppShortcut","AppIntentsPackage"]' > "$tmp/protocols.json"
printf '%s\n' "$PWD/app/Automation/OcculterIntents.swift" > "$tmp/sources"
printf '%s\n' "$tmp/Occulter.swiftconstvalues" > "$tmp/values"
xcrun swiftc -O -target "$target" -parse-as-library -module-name Occulter -import-objc-header app/Automation/IntentBridge.h \
    -Xfrontend -const-gather-protocols-file -Xfrontend "$tmp/protocols.json" \
    -emit-const-values-path "$tmp/Occulter.swiftconstvalues" \
    -c app/Automation/OcculterIntents.swift -o "$tmp/Occulter.o"
xcrun swiftc -target "$target" "$tmp/Occulter.o" "$tmp/OcculterApp.o" "$tmp"/*.m.o -framework Cocoa -framework Carbon -framework LocalAuthentication \
    -framework IOKit -framework QuartzCore -framework CoreBluetooth -framework ServiceManagement -o "$app"/Contents/MacOS/Occulter
xcrun appintentsmetadataprocessor --module-name Occulter --platform-family macOS \
    --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
    --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')" \
    --deployment-target "$MACOSX_DEPLOYMENT_TARGET" --target-triple "$target" \
    --source-file-list "$tmp/sources" --swift-const-vals-list "$tmp/values" \
    --output "$tmp" --deployment-aware-processing
test -s "$tmp/Metadata.appintents/extract.actionsdata"
ditto "$tmp/Metadata.appintents" "$app"/Contents/Resources/Metadata.appintents
clang -target "$target" -O2 -fobjc-arc -Wall -framework Cocoa -Iapp cli/occulter-cli.m -o "$app"/Contents/Helpers/occulter
# App Intents execution can require a team-signed app even when ad hoc
# metadata is visible in Shortcuts. Never select a keychain identity implicitly.
identity=${OCCULTER_SIGN_IDENTITY:--}
set -- --timestamp=none
if [ "${OCCULTER_DISTRIBUTION:-0}" = 1 ]; then
    test "$identity" != -
    set -- --options runtime --timestamp
fi
codesign --force "$@" -s "$identity" "$app"/Contents/Helpers/occulter
codesign --force "$@" -s "$identity" "$app"
codesign --verify --deep --strict "$app"
