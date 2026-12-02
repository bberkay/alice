# Scroll probe

Measures how smoothly real books scroll on the phone. Its result decides
whether Leaf is built with Flutter (`PLAN.md`, milestone M0).

The app shows a whole EPUB as rich text in a lazy list, and PDFs in the pdfrx
viewer, the way the reader will. A script plays the same swipes in every
scenario and reads the frame times back from the phone.

```sh
# 1. Fonts and test content, taken from the owner's books. Not kept in git.
python3 -I tool/prepare_assets.py ~/Books

# 2. One build per renderer.
flutter build apk --release --target-platform android-arm64
cp build/app/outputs/flutter-apk/app-release.apk build/probe/impeller.apk
ORG_GRADLE_PROJECT_enableImpeller=false flutter build apk --release --target-platform android-arm64
cp build/app/outputs/flutter-apk/app-release.apk build/probe/skia.apk

# 3. Run on the phone, which must be awake and unlocked.
python3 -I tool/run_probe.py --serial <address:port> --apk build/probe/impeller.apk --label impeller
python3 -I tool/run_probe.py --serial <address:port> --apk build/probe/skia.apk --label skia
```

Statistics are written to `results/<label>.json`.
