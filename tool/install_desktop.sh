#!/bin/sh
# Builds Alice and puts it where the desktop finds it:
#
#   ~/.local/lib/alice                  the app itself
#   ~/.local/bin/alice                  the command
#   ~/.local/share/applications/...     its entry in the menu, and in "Open with" for EPUB and PDF files
#   ~/.local/share/icons/hicolor/...    its icon
#
# Run it again to update. "tool/install_desktop.sh --remove" takes all of it
# away. Either way the library and the settings stay where they are, in
# ~/.local/share/alice and ~/.config/alice.
set -eu

id="io.github.bberkay.alice"
here="$(cd "$(dirname "$0")/.." && pwd)"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
app="$HOME/.local/lib/alice"
launcher="$HOME/.local/bin/alice"
entry="$data/applications/$id.desktop"
icons="$data/icons/hicolor"

# The app's id before it was called Alice everywhere.
old_ids="io.github.bberkay.leaf"

# What was installed under the app's earlier names and id goes, whichever way.
forget_old_names() {
  rm -rf "$HOME/.local/lib/leaf" "$HOME/.local/lib/feather"
  for name in leaf feather; do
    if [ -L "$HOME/.local/bin/$name" ]; then rm -f "$HOME/.local/bin/$name"; fi
  done
  for old in $old_ids; do
    rm -f "$data/applications/$old.desktop" "$icons/scalable/apps/$old.svg" "$icons/256x256/apps/$old.png"
  done
}

# Whether a menu entry is this app's own under an earlier id.
was_ours() {
  for old in $old_ids; do
    if [ "$1" = "$old.desktop" ]; then return 0; fi
  done
  return 1
}

# Tells the desktop that its menu and its icons have changed.
refresh() {
  if command -v update-desktop-database > /dev/null; then update-desktop-database "$data/applications" 2> /dev/null || true; fi
  if command -v gtk-update-icon-cache > /dev/null; then gtk-update-icon-cache -q -t "$icons" 2> /dev/null || true; fi
  if command -v kbuildsycoca6 > /dev/null; then kbuildsycoca6 > /dev/null 2>&1 || true; fi
}

if [ "${1:-}" = "--remove" ]; then
  rm -rf "$app"
  rm -f "$launcher" "$entry" "$icons/scalable/apps/$id.svg" "$icons/256x256/apps/$id.png"
  forget_old_names
  refresh
  echo "Alice is removed. Its library and its settings were left alone."
  exit 0
fi

# What EPUB and PDF files open with now. Alice offers itself for them, but
# a new entry in the reader's own folder would also quietly take the place of
# the program they open with, where none was ever chosen outright.
opens_with() { xdg-mime query default "$1" 2> /dev/null || true; }
epub_before="$(opens_with application/epub+zip)"
pdf_before="$(opens_with application/pdf)"

flutter="${FLUTTER:-$HOME/.local/share/flutter/bin/flutter}"
if ! command -v "$flutter" > /dev/null; then flutter=flutter; fi
(cd "$here" && "$flutter" build linux --release)

mkdir -p "$HOME/.local/lib" "$HOME/.local/bin" "$data/applications" "$icons/scalable/apps" "$icons/256x256/apps"

# Beside the old one first and then in its place: an Alice that is running
# carries on with what it has, and the next start is the new one.
rm -rf "$app.new" "$app.old"
cp -a "$here/build/linux/x64/release/bundle" "$app.new"
if [ -e "$app" ]; then mv "$app" "$app.old"; fi
mv "$app.new" "$app"
rm -rf "$app.old"
ln -sfn "$app/alice" "$launcher"
forget_old_names

cp "$here/assets/icon/icon.svg" "$icons/scalable/apps/$id.svg"
if command -v rsvg-convert > /dev/null; then
  rsvg-convert -w 256 -h 256 "$here/assets/icon/icon.svg" -o "$icons/256x256/apps/$id.png"
fi

cat > "$entry" <<EOF
[Desktop Entry]
Type=Application
Name=Alice
GenericName=E-book Reader
Comment=Read EPUB and PDF books
Exec="$app/alice" %f
Icon=$id
Terminal=false
Categories=Office;Viewer;
MimeType=application/epub+zip;application/pdf;
StartupNotify=true
StartupWMClass=$id
EOF

refresh

# Whatever opened these files before still does, now by name; and what
# opened with the app under an earlier id opens with it under this one.
keep() {
  if was_ours "$2"; then
    xdg-mime default "$id.desktop" "$1" 2> /dev/null || true
    return 0
  fi
  if [ -n "$2" ] && [ "$2" != "$id.desktop" ] && [ "$(opens_with "$1")" = "$id.desktop" ]; then
    xdg-mime default "$2" "$1" 2> /dev/null || true
  fi
}
keep application/epub+zip "$epub_before"
keep application/pdf "$pdf_before"

echo "Alice is installed: in the menu, and as the command \"alice\"."
