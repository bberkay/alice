# Alice

A quiet e-book reader for Linux and Android. It opens EPUB and PDF files,
keeps your books and your place in each one the same on your phone and your
computer, and translates whatever text you select.

<p align="center">
  <img src="docs/screenshots/desktop-library.png" alt="The library on the desktop: the book being read at the top, the other covers below it" width="100%">
</p>

<p align="center">
  <img src="docs/screenshots/phone-library.png" alt="The library on the phone" width="24%">
  <img src="docs/screenshots/phone-translation.png" alt="A selected word and its translation" width="24%">
  <img src="docs/screenshots/phone-library-dark.png" alt="The library in dark mode" width="24%">
  <img src="docs/screenshots/phone-settings.png" alt="The settings page" width="24%">
</p>

Alice is a personal project: one reader, made for one person's two devices,
and shared as it is. It makes choices instead of offering settings. If it
fits the way you read, you are welcome to use it.

## What it does

- **Reads EPUB and PDF** in one continuous scroll. EPUB text is set in
  Literata at a size you can change; PDF pages fill the width and zoom with a
  pinch.
- **Feels fast on a slow phone.** It was built and measured on an
  entry-level Android phone; the numbers are in [`measurements/`](measurements).
- **A library of covers**, the book you are reading on top with how far you
  are and when you last read it. On the desktop, typing filters the covers,
  books can be dropped on the window, and Alice appears under "Open with" for
  EPUB and PDF files.
- **Translates selected text** into Turkish, or into English when the text is
  already Turkish. A single word also shows its other meanings. Translations
  are kept, so the same selection is instant the second time.
- **Syncs without a server.** Books, reading positions and removals are kept
  in an S3-compatible bucket of your own (built against Backblaze B2, which
  has a free tier). The newest position wins, and a jump to a position from
  the other device can be undone. On the phone, books are only downloaded
  over an unmetered connection, such as Wi-Fi.
- **Light, dark, or the system's choice.** Progress is shown only as a
  percentage; there are no progress bars.

## What it does not do

No highlights, notes, bookmarks, search inside a book, page-turn mode,
accounts or store releases. Translation goes into Turkish only.

## Privacy

Alice sends two things over the network, and nothing else:

- **Selected text**, to Google Translate, when you select it. It uses the
  same unofficial address as Google's own browser extension, so it may stop
  working without notice.
- **Your books and reading positions**, to the bucket you set up, and only
  if you set one up.

There is no analytics and no account.

## Installing

Alice is not in any app store. The Android app is on the
[Releases](../../releases) page; everything else is built from source with
[Flutter](https://docs.flutter.dev/get-started/install) 3.50 (Dart 3.14).

**Linux.** Flutter's [Linux requirements](https://docs.flutter.dev/platform-integration/linux/setup)
(clang, CMake, Ninja, pkg-config and the GTK 3 headers), then:

```sh
tool/install_desktop.sh
```

This builds Alice and installs it for your user: the app in
`~/.local/lib/alice`, the command `alice`, a menu entry and an icon. It
offers itself for EPUB and PDF files without changing what they open with by
default. Run it again to update; `tool/install_desktop.sh --remove` takes it
all away again. Your library is kept elsewhere and is not touched by either.

**Android.** Download the APK from [Releases](../../releases) and open it on
the phone, or build it yourself with the Android SDK installed:

```sh
flutter build apk --release --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

The APK is signed with the key described in
`~/.config/leaf/signing/key.properties`, or in the file named by
`LEAF_KEY_PROPERTIES` (`storeFile`, `storePassword`, `keyAlias`,
`keyPassword`), if there is one, and with Android's debug key if not. A phone only accepts an update signed with the same key as the
app it has, so keep the key safe.

## Releases

Pushing a version tag builds a signed APK on GitHub and attaches it to a new
release ([`.github/workflows/release.yml`](.github/workflows/release.yml)):

1. Raise the version in `pubspec.yaml` and in `lib/app/version.dart`; a test
   checks that the two agree.
2. Commit, then tag the commit with that version and push both:
   `git tag v1.5.9 && git push origin main v1.5.9`.

The workflow runs the analyzer and the tests first, and stops if the tag and
the version differ. It signs with the app's own key, which it reads from four
repository secrets: `ANDROID_KEYSTORE_BASE64` (the keystore file, as
base64), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and
`ANDROID_KEY_PASSWORD`. Without them it stops, since an APK signed with any
other key cannot update the app on a phone. Started by hand from the Actions
tab, it builds the APK without releasing it.

## Setting up sync

1. Create a **private** bucket in Backblaze B2 (or any S3-compatible storage)
   and an application key limited to that bucket. In B2, set the bucket's
   lifecycle to "Keep only the last version of the file": reading positions
   are rewritten often.
2. On the desktop, write the connection to `~/.config/leaf/b2.json` and make
   it readable only by you (`chmod 600`):

   ```json
   {
     "endpoint": "s3.eu-central-003.backblazeb2.com",
     "bucket": "your-bucket",
     "keyId": "your-key-id",
     "applicationKey": "your-application-key"
   }
   ```

   `dart run tool/remote_check.dart ~/.config/leaf/b2.json` checks that it
   works.
3. To bring in the phone, open Settings on the desktop and choose
   **Show the code** under "Another device". Point the phone's camera at the
   code, or copy the text and paste it into Alice's settings on the phone.

## Where things are kept

| | Linux | Android |
|---|---|---|
| Books, covers, positions | `~/.local/share/io.github.bberkay.leaf` | the app's private storage |
| Sync connection | `~/.config/leaf/b2.json` | the app's private storage |

## Working on it

```sh
flutter analyze
flutter test
flutter run -d linux
dart run tool/inspect_epub.dart book.epub    # what the parser makes of a book
```

Some tests also read real books from `~/Books` when that folder exists, and
are skipped when it does not. `LEAF_README_SHOTS=docs/screenshots flutter
test test/visual/readme_test.dart` redraws the pictures above, from books in
the public domain. `tool/headless.sh` plays a script against the real
desktop app without showing a window, and `tool/measure_phone.py` times the
app on a phone connected over adb.

| Folder | What is in it |
|---|---|
| `lib/book`, `lib/epub`, `lib/pdf`, `lib/reader` | opening and showing books |
| `lib/library` | the library, covers and their colours |
| `lib/sync` | the bucket, the sync itself and the setup code |
| `lib/translate` | translation and its cache |
| `lib/app` | theme, settings, paths, the measuring build |
| `measurements/` | what was measured on the phone at each step |
| `PLAN.md` | the plan the app was built from, and every decision along the way |

The app was first called Leaf, then Feather. The old name lives on where
nobody looks: the app id `io.github.bberkay.leaf`, the Dart package, and the
`~/.config/leaf` folder.

## Licence

[MIT](LICENSE). The bundled fonts, Literata and Inter, are under the SIL Open
Font License; see [`assets/fonts`](assets/fonts).
