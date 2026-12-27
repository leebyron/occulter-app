#!/bin/sh
# Source from the repository root. Verify the release archive before running any tool.
set -eu
sparkle=build/sparkle-2.10.1
archive=build/Sparkle-2.10.1.tar.xz
mkdir -p build
if [ ! -f "$archive" ]; then
    curl --fail --location --retry 3 --remove-on-error -o "$archive" \
        https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-2.10.1.tar.xz
fi
echo "1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27  $archive" | shasum -a 256 -c -
if [ ! -f "$sparkle/.ready" ]; then
    mkdir -p "$sparkle"
    tar -xf "$archive" -C "$sparkle" ./bin ./Sparkle.framework ./LICENSE
    touch "$sparkle/.ready"
fi
echo "43c249771bafc3aa581228abae00731a012d324691b8292860896635050be76b  $sparkle/bin/sign_update" | shasum -a 256 -c -
echo "c37679f98d9121981cf7b2d18592fdc8b44931bffa604acf10c9e11791b6222e  $sparkle/bin/generate_keys" | shasum -a 256 -c -
