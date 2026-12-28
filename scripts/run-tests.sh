#!/bin/sh
# Production state, helper, and UI fixtures. No real display writes or OS lock.
set -eu
cd "$(dirname "$0")/.."
. ./scripts/sparkle.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/occulter-tests.XXXXXX")
trap 'rm -rf "$work"' EXIT
if [ "$#" -eq 0 ]; then
    ./tests/settings-schema.sh
    ./tests/release-tags.sh
    set -- update proximity private-api endurance input blocking idle-filter shortcut guard guard-panel guard-integration helper-timeout \
        helper-connection helper-transport display-recovery recovery-record panel-recovery display display-events \
        reconnect-settle reconnect-cover power-timers authentication attachment-auth auth cover-handoff curtain awake-session status-menu duration until command login-item cli-settings accessibility-guide intents localization
fi
for source in app/Session/*.m app/Display/*.m app/Authentication/*.m app/Menu/*.m app/Input/*.m app/Automation/*.m app/Settings/*.m; do
    clang -O2 -fobjc-arc -Wall -c -F "$sparkle" -Iapp "$source" -o "$work/${source##*/}.o"
done
# Fixtures that compile a component with mocked system calls supply their own implementation.
ar -rcs "$work/components.a" "$work"/*.o
for test in "$@"; do
    case "$test" in
        *[!a-z-]*|'') exit 2 ;;
    esac
    if [ "$test" = awake-session ]; then
        clang -Iapp -O2 -fobjc-arc -framework Foundation tests/awake-session-test.m "$work/AwakeSession.m.o" -o "$work/$test"
        "$work/$test"
        continue
    fi
    if [ "$test" = intents ]; then
        xcrun swiftc -parse-as-library app/Automation/OcculterIntents.swift tests/intents-test.swift -o "$work/intents"
        "$work/intents"
        continue
    fi
    clang -Iapp -O2 -fobjc-arc -F "$sparkle" -framework Sparkle -Wl,-rpath,"$PWD/$sparkle" -framework Cocoa -framework Carbon -framework LocalAuthentication \
        -framework IOKit -framework QuartzCore -framework CoreBluetooth -framework ServiceManagement "tests/$test-test.m" "$work/components.a" -o "$work/$test"
    if [ "$test" = localization ]; then
        bundle="$work/Localization.app/Contents"
        mkdir -p "$bundle/MacOS" "$bundle/Resources"
        cp -R app/Resources/*.lproj "$bundle/Resources/"
        cp "$work/$test" "$bundle/MacOS/Localization"
        for locale in fr_FR es_ES de_DE; do
            language=${locale%_*}
            "$bundle/MacOS/Localization" -AppleLanguages "($language)" -AppleLocale "$locale" -TestLanguage "$language"
        done
    elif [ "$test" = private-api ]; then
        for scenario in DisplayServicesGetBrightness DisplayServicesSetBrightness DisplayServicesCanChangeBrightness \
            read-error write-error SACLockScreenImmediate ControlCenterCopyClockDateFormatter time picker; do
            "$work/$test" "$scenario"
        done
    else
        "$work/$test"
    fi
done
