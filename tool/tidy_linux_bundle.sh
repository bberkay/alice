#!/bin/sh
# Readies the Linux build for being packed. The plugins' libraries come out of
# the build remembering the folder they were built in as a place to look for
# other libraries, a folder that is on no one else's machine; they are told to
# look beside themselves instead, where the rest of the app's libraries are.
# Needs patchelf. tool/make_appimage.sh and tool/make_packages.sh run it.
set -eu

bundle="$(cd "$(dirname "$0")/.." && pwd)/build/linux/x64/release/bundle"
for library in "$bundle"/lib/*.so; do
  case "$(patchelf --print-rpath "$library")" in
    '' | '$ORIGIN') ;;
    *) patchelf --set-rpath '$ORIGIN' "$library" ;;
  esac
done
