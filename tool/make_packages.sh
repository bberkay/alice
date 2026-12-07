#!/bin/sh
# Packs the Linux build of Alice as a .deb, for Debian and Ubuntu, and an
# .rpm, for Fedora and openSUSE, into build/packaging. What goes in, and where,
# is in linux/packaging/nfpm.yaml.
#
#   flutter build linux --release
#   tool/make_packages.sh [nfpm]
#
# nfpm (https://nfpm.goreleaser.com) is one program that makes both; the
# release workflow fetches a fixed version of it.
set -eu

here="$(cd "$(dirname "$0")/.." && pwd)"
tool="${1:-nfpm}"
cd "$here"
version="$(sed -n 's/^version: *\([0-9][0-9.]*\)+.*/\1/p' pubspec.yaml)"
if [ ! -x build/linux/x64/release/bundle/alice ]; then
  echo "Build the app first: flutter build linux --release" >&2
  exit 1
fi

tool/tidy_linux_bundle.sh

mkdir -p build/packaging
rm -f build/packaging/*.deb build/packaging/*.rpm
rsvg-convert -w 256 -h 256 assets/icon/icon.svg -o build/packaging/icon-256.png
for kind in deb rpm; do
  VERSION="$version" "$tool" package --config linux/packaging/nfpm.yaml --packager "$kind" --target build/packaging/
done
ls build/packaging/*.deb build/packaging/*.rpm
