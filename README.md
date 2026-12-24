# Alice

A quiet e-book reader for Linux, Windows and Android. It opens EPUB and PDF files,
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

Alice is not in any app store. Each version is on the [Releases](../../releases)
page as an AppImage, a .deb and an .rpm for Linux, an installer and a .zip for
Windows, and an APK for Android. To build it yourself,
you need [Flutter](https://docs.flutter.dev/get-started/install) 3.50 (Dart 3.14).

**Linux, the AppImage.** Download `Alice-<version>-x86_64.AppImage`, make it
executable and start it:

```sh
chmod +x Alice-*-x86_64.AppImage
./Alice-*-x86_64.AppImage
```

It is one file with everything in it except GTK, which every Linux desktop
has. It is built on Ubuntu 24.04 and runs on that or anything newer. It does
not add itself to the menu or to "Open with"; an AppImage manager such as
Gear Lever does that, or install from source as below.

**Debian and Ubuntu.** Download `alice_<version>-1_amd64.deb`, then:

```sh
sudo apt install ./alice_*_amd64.deb
```

**Fedora and openSUSE.** Download `alice-<version>-1.x86_64.rpm`, then
`sudo dnf install ./alice-*.x86_64.rpm`, or `sudo zypper install` on openSUSE.

The packages put Alice in the menu and under "Open with" for EPUB and PDF
files, and the command `alice` on the path. Like the AppImage, they are built
on Ubuntu 24.04, and are meant for it, Debian 13, Fedora 40 or anything newer.

**Linux, from source.** Flutter's [Linux requirements](https://docs.flutter.dev/platform-integration/linux/setup)
(clang, CMake, Ninja, pkg-config and the GTK 3 headers), then:

```sh
tool/install_desktop.sh
```

This builds Alice and installs it for your user: the app in
`~/.local/lib/alice`, the command `alice`, a menu entry and an icon. It
offers itself for EPUB and PDF files without changing what they open with by
default. Run it again to update; `tool/install_desktop.sh --remove` takes it
all away again. Your library is kept elsewhere and is not touched by either.

**Windows.** Download `Alice-<version>-x64-setup.exe` and run it. It needs
64-bit Windows 10 or newer and no administrator: Alice is installed for your
user, in the Start menu and under "Open with" for EPUB and PDF files. Alice is
not signed, so Windows may warn that it does not know the publisher; "More
info" and then "Run anyway" goes on. Removing Alice in Windows' settings leaves
your library where it is.

`Alice-<version>-x64.zip` is the same without the installer: unpack it anywhere
and start `alice.exe`. It does not add itself to "Open with".

To build it yourself, you need Flutter's
[Windows requirements](https://docs.flutter.dev/platform-integration/windows/setup)
(Visual Studio with "Desktop development with C++"), then
`flutter build windows --release`. The app is then in
`build\windows\x64\runner\Release`.

**Android.** Download the APK from [Releases](../../releases) and open it on
the phone, or build it yourself with the Android SDK installed:

```sh
flutter build apk --release --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

The APK is signed with the key described in
`~/.config/alice/signing/key.properties`, or in the file named by
`ALICE_KEY_PROPERTIES` (`storeFile`, `storePassword`, `keyAlias`,
`keyPassword`), if there is one, and with Android's debug key if not. A phone only accepts an update signed with the same key as the
app it has, so keep the key safe.

## Releases

Pushing a version tag builds the AppImage, the .deb, the .rpm, the Windows
installer and .zip, and a signed APK on GitHub and attaches them to a new release
([`.github/workflows/release.yml`](.github/workflows/release.yml)):

1. Raise the version in `pubspec.yaml` and in `lib/app/version.dart`; a test
   checks that the two agree.
2. Commit, then tag the commit with that version and push both:
   `git tag v1.6.1 && git push origin main v1.6.1`.

The workflow runs the analyzer and the tests first, and stops if the tag and
the version differ. It signs with the app's own key, which it reads from four
repository secrets: `ANDROID_KEYSTORE_BASE64` (the keystore file, as
base64), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and
`ANDROID_KEY_PASSWORD`. Without them it stops, since an APK signed with any
other key cannot update the app on a phone. Started by hand from the Actions
tab, it builds them without releasing them.

`tool/make_appimage.sh` and `tool/make_packages.sh` make the same AppImage,
.deb and .rpm from a local Linux build, with patchelf,
[appimagetool](https://github.com/AppImage/appimagetool) and
[nfpm](https://nfpm.goreleaser.com). On Windows,
`tool\make_windows_packages.ps1` makes the installer and the .zip, with
[Inno Setup](https://jrsoftware.org/isinfo.php).

## Setting up sync

1. Create a **private** bucket in Backblaze B2 (or any S3-compatible storage)
   and an application key limited to that bucket. In B2, set the bucket's
   lifecycle to "Keep only the last version of the file": reading positions
   are rewritten often.
2. On the desktop, write the connection to `~/.config/alice/b2.json` and make
   it readable only by you (`chmod 600`), or on Windows to
   `%LOCALAPPDATA%\Alice\b2.json`:

   ```json
   {
     "endpoint": "s3.eu-central-003.backblazeb2.com",
     "bucket": "your-bucket",
     "keyId": "your-key-id",
     "applicationKey": "your-application-key"
   }
   ```

   `dart run tool/remote_check.dart ~/.config/alice/b2.json` checks that it
   works.
3. To bring in the phone, or another computer, open Settings on the desktop and choose
   **Show the code** under "Another device". Point the phone's camera at the
   code, or copy the text and paste it into Alice's settings there.

## Where things are kept

| | Linux | Windows | Android |
|---|---|---|---|
| Books, covers, positions | `~/.local/share/alice` | `%LOCALAPPDATA%\Alice` | the app's private storage |
| Sync connection | `~/.config/alice/b2.json` | `%LOCALAPPDATA%\Alice\b2.json` | the app's private storage |

## Licence

[MIT](LICENSE). The bundled fonts, Literata and Inter, are under the SIL Open
Font License; see [`assets/fonts`](assets/fonts).
