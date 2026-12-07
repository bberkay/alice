#!/bin/sh
# Runs the diagnostics build of Alice where nobody sees it: inside a KWin that
# has no screen, with its own session bus, so the desktop in use is left alone.
# The app plays the script given first (lib/app/diagnostics.dart lists the
# steps) and its log comes out here. Unless ALICE_DATA names a folder, the app
# gets an empty library that is thrown away afterwards.
#
#   flutter build linux --release --dart-define=ALICE_DIAGNOSTICS=true
#   tool/headless.sh script.txt [book.epub]
set -eu

here="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

export ALICE_SCRIPT="$(realpath "$1")"
export ALICE_BOOK="${2:+$(realpath "$2")}"
export ALICE_DATA="${ALICE_DATA:-$work/data}"
export ALICE_BINARY="$here/build/linux/x64/release/bundle/alice"
export ALICE_LOG="$work/log"
mkdir -p "$ALICE_DATA"

# KWin takes the program to run as one word, so the words go into a file.
cat > "$work/run" <<'EOF'
#!/bin/sh
if [ -n "$ALICE_BOOK" ]; then
  exec "$ALICE_BINARY" "$ALICE_BOOK" > "$ALICE_LOG" 2>&1
fi
exec "$ALICE_BINARY" > "$ALICE_LOG" 2>&1
EOF
chmod +x "$work/run"

timeout "${ALICE_TIMEOUT:-120}" dbus-run-session -- kwin_wayland --virtual \
  --width "${ALICE_WIDTH:-1100}" --height "${ALICE_HEIGHT:-900}" --socket "alice-headless-$$" \
  --no-lockscreen --no-global-shortcuts --exit-with-session "$work/run" > "$work/kwin" 2>&1 || true
cat "$ALICE_LOG"
