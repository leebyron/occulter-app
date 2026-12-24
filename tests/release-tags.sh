#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
for tag in v0.120 v1.0 v1.2.3; do
    ./scripts/check-tag.sh "$tag"
done
for tag in '' 1.2 v1 v01.2 v1.02 v1.2-beta v1.2.3+build v1.2.3.4 'v1.2/other'; do
    if ./scripts/check-tag.sh "$tag" 2>/dev/null; then
        echo "Unexpected final tag: $tag" >&2
        exit 1
    fi
done
