# Scroll probe

Measures how smoothly real books scroll on the phone. Its result decided that
Leaf is built with Flutter and its default renderer (`PLAN.md`, milestone M0).
The numbers are in `results/RESULTS.md`. Run it again before adopting a new
Flutter version.

The app shows a whole EPUB as rich text in a lazy list, and PDFs in the pdfrx
viewer, the way the reader will. A script plays the same swipes in every
scenario and reads back the frame times and how far the content moved.

```sh
# 1. Fonts and test content, taken from the owner's books. Not kept in git.
python3 -I tool/prepare_assets.py ~/Books

# 2. Build. TIME_RENDERING also times PDFium on its own before each PDF opens.
flutter build apk --release --target-platform android-arm64 --dart-define=TIME_RENDERING=true
mkdir -p build/probe && cp build/app/outputs/flutter-apk/app-release.apk build/probe/impeller.apk

# 3. Run on the phone, which must be awake and unlocked.
python3 -I tool/run_probe.py --serial <address:port> --apk build/probe/impeller.apk --label impeller
```

To compare with Flutter's older Skia renderer, build with the environment
variable `ORG_GRADLE_PROJECT_enableImpeller=false`.

A long press on the left half of the app's home screen sends five sentences to
the translation service and logs how long each answer took.

## Desktop window

```sh
flutter build linux --release
python3 -I tool/desktop_check.py --label wayland-scrolling --scroll
python3 -I tool/desktop_check.py --label xwayland-scrolling --scroll --x11
```

This opens the Linux build on KDE Plasma and resizes and moves its window with
KWin scripts, checking after every change that the app saw the new size and is
still drawing. Run it again after a Flutter upgrade or a change of display
scale.
