#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
# Shared minimum for Apple silicon and Intel. Build only for the host architecture.
export MACOSX_DEPLOYMENT_TARGET=13.0
mkdir -p build/Occulter.app/Contents/Helpers build/Occulter.app/Contents/MacOS build/Occulter.app/Contents/Resources
sh app/Artwork/build-icon.sh
cp build/Occulter.icns build/Occulter.app/Contents/Resources/
cat >build/Occulter.app/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Occulter</string>
<key>CFBundleIconFile</key><string>Occulter.icns</string>
<key>CFBundleDisplayName</key><string>Occulter</string>
<key>CFBundleName</key><string>Occulter</string>
<key>CFBundleIdentifier</key><string>com.leebyron.occulter</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>120</string>
<key>CFBundleShortVersionString</key><string>0.120</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Occulter uses Bluetooth to detect when you walk away with your selected device and hide the screen.</string>
<key>NSAppleEventsUsageDescription</key><string>Occulter asks macOS to confirm when you choose Restart or Shut Down.</string>
<key>LSMinimumSystemVersion</key><string>${MACOSX_DEPLOYMENT_TARGET}</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
# Compile in the main app so actions share the menu's session and authentication state.
tmp=$(mktemp -d "${TMPDIR:-/tmp}/occulter-intents.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
target="$(uname -m)-apple-macosx$MACOSX_DEPLOYMENT_TARGET"
clang -Werror=unguarded-availability-new -O2 -fobjc-arc -Wall -Iapp -c app/Occulter.m -o "$tmp/OcculterApp.o"
for source in app/Session/*.m app/Display/*.m app/Authentication/*.m app/Menu/*.m app/Input/*.m app/Automation/*.m app/Settings/*.m; do
    clang -Werror=unguarded-availability-new -O2 -fobjc-arc -Wall -c -Iapp "$source" -o "$tmp/${source##*/}.o"
done
printf '%s\n' '["AppIntent","AppShortcutsProvider","AppEnum","AppEntity","AppShortcut","AppIntentsPackage"]' > "$tmp/protocols.json"
printf '%s\n' "$PWD/app/Automation/OcculterIntents.swift" > "$tmp/sources"
printf '%s\n' "$tmp/Occulter.swiftconstvalues" > "$tmp/values"
xcrun swiftc -O -target "$target" -parse-as-library -module-name Occulter -import-objc-header app/Automation/IntentBridge.h \
    -Xfrontend -const-gather-protocols-file -Xfrontend "$tmp/protocols.json" \
    -emit-const-values-path "$tmp/Occulter.swiftconstvalues" \
    -c app/Automation/OcculterIntents.swift -o "$tmp/Occulter.o"
xcrun swiftc -target "$target" "$tmp/Occulter.o" "$tmp/OcculterApp.o" "$tmp"/*.m.o -framework Cocoa -framework Carbon -framework LocalAuthentication \
    -framework IOKit -framework QuartzCore -framework CoreBluetooth -framework ServiceManagement -o build/Occulter.app/Contents/MacOS/Occulter
xcrun appintentsmetadataprocessor --module-name Occulter --platform-family macOS \
    --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
    --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')" \
    --deployment-target "$MACOSX_DEPLOYMENT_TARGET" --target-triple "$target" \
    --source-file-list "$tmp/sources" --swift-const-vals-list "$tmp/values" \
    --output "$tmp" --deployment-aware-processing
test -s "$tmp/Metadata.appintents/extract.actionsdata"
ditto "$tmp/Metadata.appintents" build/Occulter.app/Contents/Resources/Metadata.appintents
clang -O2 -fobjc-arc -Wall -framework Cocoa -Iapp cli/occulter-cli.m -o build/Occulter.app/Contents/Helpers/occulter
# App Intents execution can require a team-signed app even when ad hoc
# metadata is visible in Shortcuts. Never select a keychain identity implicitly.
identity=${OCCULTER_SIGN_IDENTITY:--}
codesign --force --timestamp=none -s "$identity" build/Occulter.app/Contents/Helpers/occulter
codesign --force --timestamp=none -s "$identity" build/Occulter.app
codesign --verify --deep --strict build/Occulter.app
