#!/bin/sh
# Packs the Linux build of Alice into one file that runs on most Linux
# desktops, an AppImage, and writes it to build/Alice-<version>-x86_64.AppImage.
#
#   flutter build linux --release
#   tool/make_appimage.sh [appimagetool]
#
# appimagetool is the AppImage project's own packer
# (https://github.com/AppImage/appimagetool); the release workflow fetches a
# fixed version of it. GTK and the other libraries every Linux desktop has are
# not put in: the AppImage uses the system's own.
set -eu

here="$(cd "$(dirname "$0")/.." && pwd)"
tool="${1:-appimagetool}"
id="io.github.bberkay.alice"
version="$(sed -n 's/^version: *\([0-9][0-9.]*\)+.*/\1/p' "$here/pubspec.yaml")"
bundle="$here/build/linux/x64/release/bundle"
if [ ! -x "$bundle/alice" ]; then
  echo "Build the app first: flutter build linux --release" >&2
  exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
dir="$work/Alice.AppDir"
mkdir -p "$dir/usr/lib" "$dir/usr/share/applications" \
  "$dir/usr/share/icons/hicolor/scalable/apps" "$dir/usr/share/icons/hicolor/256x256/apps"
cp -a "$bundle" "$dir/usr/lib/alice"

# What runs when the AppImage is started: the app, with whatever it was given.
cat > "$dir/AppRun" <<'EOF'
#!/bin/sh
here="$(dirname "$(readlink -f "$0")")"
exec "$here/usr/lib/alice/alice" "$@"
EOF
chmod +x "$dir/AppRun"

cat > "$dir/usr/share/applications/$id.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Alice
GenericName=E-book Reader
Comment=Read EPUB and PDF books
Exec=alice %f
Icon=$id
Terminal=false
Categories=Office;Viewer;
MimeType=application/epub+zip;application/pdf;
StartupNotify=true
StartupWMClass=$id
EOF

cp "$here/assets/icon/icon.svg" "$dir/usr/share/icons/hicolor/scalable/apps/$id.svg"
rsvg-convert -w 256 -h 256 "$here/assets/icon/icon.svg" -o "$dir/usr/share/icons/hicolor/256x256/apps/$id.png"
ln -s "usr/share/applications/$id.desktop" "$dir/$id.desktop"
ln -s "usr/share/icons/hicolor/256x256/apps/$id.png" "$dir/$id.png"
ln -s "$id.png" "$dir/.DirIcon"

out="$here/build/Alice-$version-x86_64.AppImage"
rm -f "$out"
ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$tool" --no-appstream "$dir" "$out"
echo "$out"
