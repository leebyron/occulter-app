#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
arch=${OCCULTER_ARCH:-$(uname -m)}
case "$arch" in arm64|x86_64) ;; *) echo "Unsupported architecture: $arch" >&2; exit 2 ;; esac
version=${OCCULTER_VERSION:-0.120}
./scripts/check-tag.sh "v$version"
out=${OCCULTER_OUTPUT:-build}
app="$out/Occulter.app"

. ./scripts/sparkle.sh
export MACOSX_DEPLOYMENT_TARGET=13.0
mkdir -p "$app"/Contents/Helpers "$app"/Contents/MacOS "$app"/Contents/Resources
mkdir -p "$app/Contents/Frameworks"
ditto "$sparkle/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE"
sh app/Artwork/build-icon.sh
cp build/Occulter.icns "$app"/Contents/Resources/
cp -R app/Resources/*.lproj "$app/Contents/Resources/"
cat >"$app"/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleExecutable</key><string>Occulter</string>
<key>CFBundleIconFile</key><string>Occulter.icns</string>
<key>CFBundleDisplayName</key><string>Occulter</string>
<key>CFBundleName</key><string>Occulter</string>
<key>CFBundleIdentifier</key><string>com.leebyron.occulter</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>${OCCULTER_BUILD:-120}</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>${MACOSX_DEPLOYMENT_TARGET}</string>
<key>SUFeedURL</key><string>https://github.com/leebyron/occulter-app/releases/latest/download/appcast-$arch.xml</string>
<key>SUPublicEDKey</key><string>GQfG3IdS1UFF2V9Xiew8EH3r30OITOy6T26gMUEf2Us=</string>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SURequireSignedFeed</key><true/>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUAutomaticallyUpdate</key><true/>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
for key in NSBluetoothAlwaysUsageDescription NSAppleEventsUsageDescription; do
    value=$(plutil -extract "$key" raw app/Resources/en.lproj/InfoPlist.strings)
    plutil -insert "$key" -string "$value" "$app/Contents/Info.plist"
done
# Compile in the main app so actions share the menu's session and authentication state.
tmp=$(mktemp -d "${TMPDIR:-/tmp}/occulter-intents.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
target="$arch-apple-macosx$MACOSX_DEPLOYMENT_TARGET"
clang -target "$target" -Werror=unguarded-availability-new -O2 -fobjc-arc -Wall -F "$sparkle" -Iapp -c app/Occulter.m -o "$tmp/OcculterApp.o"
for source in app/Session/*.m app/Display/*.m app/Authentication/*.m app/Menu/*.m app/Input/*.m app/Automation/*.m app/Settings/*.m; do
    clang -target "$target" -Werror=unguarded-availability-new -O2 -fobjc-arc -Wall -c -F "$sparkle" -Iapp "$source" -o "$tmp/${source##*/}.o"
done
printf '%s\n' '["AppIntent","AppShortcutsProvider","AppEnum","AppEntity","AppShortcut","AppIntentsPackage"]' > "$tmp/protocols.json"
printf '%s\n' "$PWD/app/Automation/OcculterIntents.swift" > "$tmp/sources"
printf '%s\n' "$tmp/Occulter.swiftconstvalues" > "$tmp/values"
xcrun swiftc -O -target "$target" -parse-as-library -module-name Occulter -import-objc-header app/Automation/IntentBridge.h \
    -Xfrontend -const-gather-protocols-file -Xfrontend "$tmp/protocols.json" \
    -emit-const-values-path "$tmp/Occulter.swiftconstvalues" \
    -c app/Automation/OcculterIntents.swift -o "$tmp/Occulter.o"
xcrun swiftc -target "$target" "$tmp/Occulter.o" "$tmp/OcculterApp.o" "$tmp"/*.m.o -F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    -framework Cocoa -framework Carbon -framework LocalAuthentication \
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
framework="$app/Contents/Frameworks/Sparkle.framework"
for component in XPCServices/Downloader.xpc XPCServices/Installer.xpc Autoupdate Updater.app; do
    codesign --force "$@" -s "$identity" "$framework/Versions/B/$component"
done
codesign --force "$@" -s "$identity" "$framework"
codesign --force "$@" -s "$identity" "$app"/Contents/Helpers/occulter
codesign --force "$@" -s "$identity" "$app"
codesign --verify --deep --strict "$app"
