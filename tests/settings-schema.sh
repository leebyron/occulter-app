#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/occulter-schema.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/scripts" "$work/app/Settings" "$work/app/Session"
cp scripts/check-{tag,settings-schema}.sh "$work/scripts/"
cd "$work"
git init -q
git config user.name Fixture
git config user.email fixture@example.invalid
git config commit.gpgsign false
git config tag.gpgsign false
commit() {
    git add .
    git commit -qm "Candidate" "$@"
}
blocked() {
    if ./scripts/check-settings-schema.sh "$1" >result 2>&1; then
        echo "Expected settings check to block $1" >&2
        exit 1
    fi
    grep -Fq "$2" result || { cat result >&2; exit 1; }
    rm result
}
schema() {
    echo "enum { settingsSchemaVersion = $1 };" >app/Settings/Settings.h
}

touch app/Settings/Settings.h
commit
git tag v0.124
schema 1
commit
blocked v0.124 'app/Settings/Settings.h'
commit --allow-empty -m 'Settings-Review: unchanged'
./scripts/check-settings-schema.sh v0.124
git tag v0.125
touch Guide.md
commit
./scripts/check-settings-schema.sh v0.125
touch app/Session/ProximitySignal.m
commit
blocked v0.125 'app/Session/ProximitySignal.m'
schema 2
commit
./scripts/check-settings-schema.sh v0.125
git tag v0.126
schema 1
commit -m 'Settings-Review: unchanged'
blocked v0.126 'cannot decrease'
schema 0
commit -m 'Settings-Review: unchanged'
blocked v0.126 'Expected one positive'
