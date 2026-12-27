#!/bin/bash
# Compare the reviewed commit with the last published release, not a pending tag.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/check-tag.sh "${1:-}"
base="refs/tags/$1"
git merge-base --is-ancestor "$base" HEAD || {
    echo "Cannot verify $1 as an ancestor of HEAD. Fetch release tags and history." >&2
    exit 1
}

schema() {
    local header version
    header=$(git show "$1:app/Settings/Settings.h")
    version=$(sed -nE 's/^enum *\{ *settingsSchemaVersion *= *([1-9][0-9]*) *\};$/\1/p' <<< "$header")
    if [[ ! $version =~ ^[1-9][0-9]*$ ]]; then
        echo "Expected one positive settingsSchemaVersion in $1:app/Settings/Settings.h" >&2
        exit 1
    fi
    echo "$version"
}

# These releases shipped schema 1 before it had a name.
case "$1" in
    v0.123|v0.124) previous=1 ;;
    *) previous=$(schema "$base") ;;
esac
current=$(schema HEAD)
echo "Settings schema from $1 to HEAD: $previous -> $current"
if (( current < previous )); then
    echo "Settings schema version cannot decrease." >&2
    exit 1
fi
if (( current > previous )); then exit 0; fi

# Follow settings into their consumers and the Sparkle defaults in build.sh.
changed=$(git diff --no-renames --name-only "$base" HEAD -- \
    app/Settings app/PreferenceKeys.h app/Occulter.m app/Session app/Input \
    app/Authentication app/Menu scripts/build.sh)
if [[ -z $changed ]]; then exit 0; fi
printf 'Settings review needed for changes since %s:\n%s\n' "$1" "$changed"
review=$(git log -1 --format='%(trailers:key=Settings-Review,valueonly)' HEAD)
if [[ $review == unchanged ]]; then
    echo "Release commit confirms settings are unchanged."
    exit 0
fi
echo "Increment settingsSchemaVersion in app/Settings/Settings.h for changes to settings, behavior or defaults." >&2
echo "Otherwise add the trailer 'Settings-Review: unchanged' to the release commit after reviewing the diff." >&2
exit 1
