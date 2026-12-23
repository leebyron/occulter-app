#!/bin/sh
# Regenerate the deployable images only when the artwork changes.
set -eu
cd "$(dirname "$0")"
mkdir -p ../build
clang -O2 -fobjc-arc -framework Cocoa render.m -o ../build/render
../build/render
for name in corona eyes menu-eyes; do
  ffmpeg -loglevel error -y -i "../build/$name.png" -c:v libwebp -lossless 1 -compression_level 6 "public/$name.webp"
done
ffmpeg -loglevel error -y -i artwork/eclipse.jpg -vf scale=1280:-2 -c:v libwebp -quality 90 public/eclipse.webp
ffmpeg -loglevel error -y -i artwork/occulter.png -vf scale=64:64 public/favicon.png
