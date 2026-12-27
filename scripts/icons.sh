#!/bin/sh
# Render the same opaque vector mark for iOS, watchOS and the browser.
set -eu
cd "$(dirname "$0")/.."
phone=ios/Fitness/Assets.xcassets/AppIcon.appiconset/icon.png
rsvg-convert -b '#092f2b' web/mark.svg -o "$phone"
cp "$phone" ios/FitnessWatch/Assets.xcassets/AppIcon.appiconset/icon.png
for n in 180 192 512
do
  rsvg-convert -b '#092f2b' -w "$n" -h "$n" web/mark.svg -o "web/icon-$n.png"
done
