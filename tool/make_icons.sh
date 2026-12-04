#!/bin/sh
# Draws the Android app's plain icons, which only phones older than Android 8
# show, from assets/icon/feather.svg. Newer phones put the icon together from
# res/drawable/ic_launcher_foreground.xml and a colour, and the desktop uses
# the SVG as it is. Run this after changing the drawing.
set -eu
here="$(cd "$(dirname "$0")/.." && pwd)"
res="$here/android/app/src/main/res"
for pair in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  rsvg-convert -w "${pair#*:}" -h "${pair#*:}" "$here/assets/icon/feather.svg" -o "$res/mipmap-${pair%%:*}/ic_launcher.png"
done
