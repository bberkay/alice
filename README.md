# Alice

A personal e-book reader for Linux and Android. It opens EPUB and PDF files,
keeps the books and the reading place the same on both devices, and
translates selected text.

`PLAN.md` describes what Alice is and how it was built. `measurements/` holds
what was measured on the phone at the end of each step, and `probe/` the tests
that were run on the phone and the desktop before building started.

The app was called Leaf at first, then Feather, and is called Alice since
2026-12-07. It is still called Leaf wherever nobody looks: in its id, in the
names of its folders, in the code. The icon is a feather, a leftover from its
second name, to be redrawn.

## Installing

**On the desktop**, `tool/install_desktop.sh` builds Alice and puts it in
`~/.local/lib/alice`, with the command `alice`, an entry in the menu and its
icon. It offers itself for EPUB and PDF files under "Open with" and leaves
alone what they open with by default. Run it again to update;
`tool/install_desktop.sh --remove` takes all of it away. The library and the
settings are elsewhere and are not touched by either.

**On the phone**, build the app and install it over adb:

```sh
flutter build apk --release --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

The app is signed with the key named in `~/.config/leaf/signing/key.properties`
(`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) if that file exists,
and with Android's debug key if not. A phone only takes an update that is
signed with the same key as the app it has, so the key is worth keeping.

## Syncing

Books and places are kept in a bucket that speaks the S3 protocol; Alice was
built against Backblaze B2. Make a private bucket and a key limited to it, and
write them to `~/.config/leaf/b2.json`, readable by you alone:

```json
{
  "endpoint": "s3.eu-central-003.backblazeb2.com",
  "bucket": "",
  "keyId": "",
  "applicationKey": ""
}
```

`dart run tool/remote_check.dart ~/.config/leaf/b2.json` tries it out. The
phone gets the same from the desktop: the settings page there shows a code
under "Set up another device", to point the phone's camera at or to paste on
the phone's own settings page.

## Working on it

Flutter is installed in `~/.local/share/flutter` and is not on the `PATH`.

```sh
flutter analyze
flutter test                              # includes the owner's books in ~/Books when they are there
flutter run -d linux
dart run tool/inspect_epub.dart book.epub # what the parser makes of a book
tool/headless.sh script.txt               # the real app out of sight, playing a script
python3 -I tool/measure_phone.py --help   # the real app on the phone, timed
```

The icon is drawn in `assets/icon/feather.svg`; `tool/make_icons.sh` makes the
phone's plain icons from it.

## Licence

MIT. The bundled fonts, Literata and Inter, are under the SIL Open Font
License; see `assets/fonts`.
