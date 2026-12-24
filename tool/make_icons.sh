#!/bin/sh
# Draws the Android app's plain icons, which only phones older than Android 8
# show, from assets/icon/icon.svg. Newer phones put the icon together from
# res/drawable/ic_launcher_foreground.xml and a colour, and the Linux desktop uses
# the SVG as it is. Run this after changing the drawing.
set -eu
here="$(cd "$(dirname "$0")/.." && pwd)"
res="$here/android/app/src/main/res"
for pair in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  rsvg-convert -w "${pair#*:}" -h "${pair#*:}" "$here/assets/icon/icon.svg" -o "$res/mipmap-${pair%%:*}/ic_launcher.png"
done

# The Windows app's icon: one file with a picture for each size Windows asks for.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
set --
for size in 16 20 24 32 40 48 64 256; do
  rsvg-convert -w "$size" -h "$size" "$here/assets/icon/icon.svg" -o "$work/$size.png"
  set -- "$@" "$work/$size.png"
done
magick "$@" "$here/windows/runner/resources/app_icon.ico"
