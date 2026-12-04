#!/bin/sh
# Runs the diagnostics build of Feather where nobody sees it: inside a KWin that
# has no screen, with its own session bus, so the desktop in use is left alone.
# The app plays the script given first (lib/app/diagnostics.dart lists the
# steps) and its log comes out here. Unless LEAF_DATA names a folder, the app
# gets an empty library that is thrown away afterwards.
#
#   flutter build linux --release --dart-define=LEAF_DIAGNOSTICS=true
#   tool/headless.sh script.txt [book.epub]
set -eu

here="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

export LEAF_SCRIPT="$(realpath "$1")"
export LEAF_BOOK="${2:+$(realpath "$2")}"
export LEAF_DATA="${LEAF_DATA:-$work/data}"
export LEAF_BINARY="$here/build/linux/x64/release/bundle/feather"
export LEAF_LOG="$work/log"
mkdir -p "$LEAF_DATA"

# KWin takes the program to run as one word, so the words go into a file.
cat > "$work/run" <<'EOF'
#!/bin/sh
if [ -n "$LEAF_BOOK" ]; then
  exec "$LEAF_BINARY" "$LEAF_BOOK" > "$LEAF_LOG" 2>&1
fi
exec "$LEAF_BINARY" > "$LEAF_LOG" 2>&1
EOF
chmod +x "$work/run"

timeout "${LEAF_TIMEOUT:-120}" dbus-run-session -- kwin_wayland --virtual \
  --width "${LEAF_WIDTH:-1100}" --height "${LEAF_HEIGHT:-900}" --socket "leaf-headless-$$" \
  --no-lockscreen --no-global-shortcuts --exit-with-session "$work/run" > "$work/kwin" 2>&1 || true
cat "$LEAF_LOG"
