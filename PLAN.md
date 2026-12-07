# Alice: e-book reader plan

**Alice** is a personal e-book reader for Linux and Android with cloud sync and translation, costing nothing to run.

The app was called Leaf, then Feather, and is called **Alice** since 2026-12-07. Older parts of this file and of `measurements/` still say Feather, and "Feather test" for the measuring build; they are left as they were written. The icon was a feather for a while and is a leaf again (2026-12-07).

Last updated: 2026-12-01. This version replaced an earlier plan built on Rust and Slint.

## 1. Goal

One reader app, used by one person on two devices. Open a book on the phone and continue on the desktop at the same place. Select a sentence and see it translated. No server to run, no monthly bill, and no payment card at any signup.

**Top priority: it feels fast on the phone.** The phone is a slow one (section 9). Install size and memory use do not matter. When two choices conflict, the one that feels faster to the person using it wins.

**Second priority: nothing on screen that is not needed.** Feather is designed for one person's comfort. It has no options for other people's tastes, and it decides things itself instead of asking.

The code is written to be checked by machine: tests for everything that can be tested, and screenshot checks of every screen.

## 2. Scope

### In

- Open EPUB and PDF files
- Library screen with covers and reading progress
- Reading by one continuous scroll, in both formats
- Light and dark mode
- Translate selected text (word, sentence or paragraph)
- Note links inside a book: tapping a note number shows the note
- Sync book files and reading position through Backblaze B2
- Linux desktop and Android
- Interface in English only

### Out (decided)

- Highlights and notes
- Whole-book translation
- Interface languages other than English
- Accounts, multi-user features, a backend server
- Windows, macOS, iOS
- Offline translation models
- A page-turning reading mode
- A choice of storage or translation provider in the interface
- A "Look up word" button and a dictionary
- Search inside a book (revisit only if it is missed)
- Editing a book's title, author or cover
- Other formats (MOBI, AZW3, CBZ, TXT)
- A sepia theme
- Local backup and restore (the bucket already holds everything)

## 3. Responsiveness targets

The targets were measured on the phone at the end of every milestone, and a miss was treated as a bug. The last column is what the finished app did on 2026-12-04, in a library of twenty books with syncing on (`measurements/README.md`, `measurements/m6.json`).

| Measure | Target on the phone | Measured at the end (M6) |
|---|---|---|
| Cold start to library | About 1 second | 0.65 to 0.67 seconds to the grid of twenty covers; 0.61 to 0.63 with the new look (M7) |
| Open a book at the saved place | Under 0.5 seconds | EPUB: 0.16 to 0.17 seconds the first time after the app starts, 0.03 to 0.04 after that. PDF: the last screen is shown within 0.05; sharp pages after 0.4 to 0.7 for an ordinary PDF, 4.7 to 8.0 for the one JPEG 2000 scan, which is the known exception (section 11) |
| Scrolling, EPUB and PDF | No visible stutter: at least 95 of 100 frames on time in a scripted scroll, none over 50 ms | EPUB: 98.7 to 100 of 100, longest wait 33 ms. PDF: 98.6 to 100, longest wait 49 ms |
| Response to a tap | Under 0.1 seconds | 0.06 to 0.07 seconds from the finger leaving the page to the bar starting to move |
| Translation appears | Under 1 second on a normal connection, instant from the cache | 0.2 and 0.7 seconds for two words; at once from the cache |
| Waiting on the network | Never: the app opens from what is on the device, and sync runs behind it | With a storage that never answers, on the desktop, starting and opening a book took as long as without syncing; the sync gave up behind the app after 8 seconds |

How Feather stays fast:

- **Drawing.** Everything is drawn on the GPU.
- **Opening.** A book is parsed once, when it is added. Opening it later only reads the parsed text from disk.
- **Scrolling.** Only the text near the screen is built, with a margin above and below kept ready.
- **Heavy work.** Unzipping, parsing, hashing, thumbnails and all network calls run off the interface thread.
- **PDF pages.** Pages ahead of the scroll direction are drawn before they are reached, at the sharpness the screen shows and no more.
- **Memory.** Used freely for caches. It is not a constraint.

## 4. Technology stack

One codebase in Dart, built with Flutter for both platforms.

| Layer | Choice | Maturity | Role |
|---|---|---|---|
| Framework | Flutter 3.50 (Dart 3.14) | Stable; passed the scroll test on the phone and the window check on the desktop | Interface and app logic on Linux and Android |
| EPUB | Own small parser feeding Flutter's text layout | To be built | Turns each chapter into paragraphs, headings, images and so on |
| PDF | pdfrx 3.2, built on PDFium | Stable | Scrolling viewer with zoom and text selection |
| Local data | Plain JSON files | Simple | Same layout as the cloud bucket, no database |
| Sync and storage | Backblaze B2, through its S3-compatible API | Stable | Book files and small JSON state files |
| Translation | Google Translate's keyless web endpoint | Unofficial | Selected text only |
| Credentials | System keychain (flutter_secure_storage) | Stable | Secret Service on Linux, Keystore on Android |
| Fonts | Literata for reading, Inter for the interface, both bundled | Stable | Same look on both devices |
| Packaging | APK (64-bit ARM) and a Linux bundle with a desktop entry | Stable | Installed directly, no app stores |
| Licence | MIT | | Only matters if the repository is published |

Free allowances at the time of planning: B2 gives 10 GB of storage with free transactions. Its signup page says no credit card is required. Its help pages say a phone number must be verified by SMS.

### Why these choices

- **Flutter** instead of Rust and Slint: the earlier stack was chosen to be small, and three of its parts were experimental or still to be written (the Slint Android backend, the hayro PDF renderer, an own text layout engine). Size no longer matters, so those parts only added risk. Flutter brings scrolling, text selection with handles, file pickers and keychain access ready-made.
- **PDFium** instead of hayro: PDFium is the PDF engine in Chrome. It is fast and handles scanned books, which are half of the test PDFs.
- **Flutter's text layout** instead of an own layout engine: Feather only decides what the paragraphs are. Line breaking, shaping and selection come from the framework.
- **JSON files** instead of a database: the library is dozens of books. The local folder mirrors the bucket, so sync is a file comparison.
- **Google's keyless endpoint** instead of DeepL: DeepL closed its free plan to new accounts, and the replacement is capped at 1,000,000 characters in total. Google's endpoint needs no account and answered in about 0.2 seconds in a test from the desktop. It is the same endpoint Readest's Google translator uses.
- **Backblaze B2** instead of Cloudflare R2: R2 has to be switched on through a checkout step, and the owner will not give a card. B2 is storage built for apps, with a documented API and a European region.

### Fallbacks

| If this fails | Switch to | Cost |
|---|---|---|
| Flutter misbehaves on Plasma Wayland, for example after a change of display scale | Run the desktop app through XWayland, which passed the same window check, or build with Flutter 3.47 | Slightly slower drawing |
| Google refuses the keyless endpoint, or the quality disappoints | Gemini API free tier, with a key from the owner's Google account | Slower replies, one key to create |
| B2 signup does not work | Koofr free plan over WebDAV | Its free-plan WebDAV access is unconfirmed |
| pdfrx's selection does not fit the translation panel | PDFium's text API directly, with an own selection layer | More work |

No renderer fallback is planned. The scroll test on the phone passed with Flutter's default renderer (`measurements/m0-scroll-probe.md`). The probe app is not in this repository; its record is.

### Build tools on the desktop

Installed on 2026-12-02 under the home directory, without sudo. Together with the download caches they take about 8 GB.

| What | Where |
|---|---|
| Flutter 3.50.1 with Dart 3.14.0 | `~/.local/share/flutter`. It is not on `PATH`; it is called as `~/.local/share/flutter/bin/flutter`. |
| Android SDK: platforms 35 and 36, build tools 36.0.0, NDK 28.2.13676358, CMake 3.22.1, platform tools 37.0.3 | `~/.local/share/android-sdk` |
| JDK for Android builds | `/usr/lib/jvm/java-25-temurin`, which was already installed. Flutter 3.50 supports Java up to 25, and the system default is Java 27. |
| Flutter settings (SDK and JDK paths) | `~/.config/flutter/settings` |
| Download caches | `~/.gradle` and `~/.pub-cache` |

- Flutter and Dart telemetry is switched off.
- Of the Android SDK licences, only `android-sdk-license` was accepted, which is the one these packages need.
- No shell startup file was changed.
- Nothing visible is added to the home directory. Two hidden folders are created there by the tools themselves: `~/.pub-cache` and `~/.dart-tool`.
- To remove everything: delete `~/.local/share/flutter`, `~/.local/share/android-sdk`, `~/.pub-cache`, `~/.config/flutter` and `~/.dart-tool`. `~/.gradle` existed before and also holds other projects' downloads.

### Checking the app

| Tool | What it does |
|---|---|
| `flutter test` | The parser against made-up books and all the owner's EPUBs; the reader's behaviour: place kept, bar, contents, notes, links, keyboard, wheel, pointer shapes. |
| `LEAF_SHOTS=<folder> flutter test test/visual` | Pictures of every one of the owner's EPUBs in the reader, phone-sized and desktop-sized, for looking at. They show book text, so the folder is outside the repository. |
| `tool/headless.sh` | Runs the real desktop app out of sight, in a KWin without a screen, and plays a script of waits, mouse moves, wheel notches, taps, syncs and pictures. No window appears on the desktop in use. With `LEAF_DATA` and `LEAF_DEVICE` two such runs stand in for the two devices. |
| `tool/remote_check.dart` | Tries the storage named in a connection file: writes, lists, reads, sends and fetches a file, and removes what it wrote. |
| `tool/bucket.dart` | Says what the bucket holds under a prefix, folder by folder, deletes it if told to, and carries single files there and back: for clearing away what a trial put there, and for the copy of the signing key. |
| `tool/install_desktop.sh` | Builds Feather and installs it on the desktop, or removes it. |
| `tool/measure_phone.py --library` | Flicks and drags the covers of "Feather test" as they are, and says how evenly they moved. |
| `tool/measure_phone.py` | Installs the measuring build on the phone as its own app, "Feather test", adds books to it, and times starting, adding, opening and scrolling. The Feather that is read with is not touched. |

A build measures itself only when it is made with `--dart-define=LEAF_DIAGNOSTICS=true`; the normal build has none of that code.

## 5. Architecture

```
+----------------------------------+
| Flutter interface                |  library, reader, settings, themes
+----------------------------------+
| Dart app                         |
|  - library   (JSON files)        |
|  - epub      (own parser)        |
|  - pdf       (pdfrx / PDFium)    |
|  - sync      (S3, own isolate)   |
|  - translate (Google endpoint)   |
+--------+----------------+--------+
         |                |
   Backblaze B2    Google Translate
```

- The app is local-first: everything works offline, and sync runs on top.
- Each outside service sits behind one small interface, so it can be replaced without touching the rest.

## 6. Data and sync design

### Book identity

Each book is identified by the SHA-256 hash of its file, so both devices agree on which book is which without a server.

### Layout, the same locally and in the bucket

```
books/<hash>.epub | .pdf      the book file
covers/<hash>.png             cover thumbnail
meta/<hash>.json              title, author, format, size, date added, removed flag
state/<hash>.json             reading position, time, device name
```

There is one small `meta` file per book instead of a shared library list, so two devices never write the same file for different books.

Local only: `settings.json` (theme, text size, target language), `translations/<hash>.json` (translation cache per book) and `parsed/<hash>/` (the parsed chapters of an EPUB).

### Reading position

- EPUB: chapter, block within the chapter and character within the block. It survives a change of text size or screen.
- PDF: page number plus how far down the page.
- Progress is a percentage: by characters in an EPUB, by pages in a PDF.

### Sync rules

- A whole sync runs when the app starts or comes back to the front, when a book is opened (unless one ran in the last 20 seconds) or closed, when a book is added or removed, and on "Sync now". While a book is being read, its place alone is sent: 20 seconds after it moves at the latest, and at once when the app is left or its window is closed. Closing the window waits for that, for 2.5 seconds at most. There is no background sync.
- Nothing is queued. Every sync compares what is on the device with what is in the storage and with what both were after the last sync, and settles each difference. What was changed without a connection is simply still different the next time.
- Conflict rule per book: the newest position wins. When the other device has a newer position, the book opens there, or moves there if it lies open, and offers "Continued from the phone · Undo" for 15 seconds.
- Book files upload once. A book the other device has added is in the library at once, shown paler until its file has come. Files come by themselves on Wi-Fi; on mobile data a book is fetched when it is opened. A fetched book is kept only if it matches its fingerprint.
- Removing a book removes it everywhere, after a confirmation. The `meta` file stays behind with the time of removal, so the other device learns of it and does not upload the book again.
- Nothing on a device is deleted because the storage lacks it: an emptied bucket is filled again, not obeyed.
- Syncing runs in an isolate of its own, away from the screen, whatever there is to compare or to carry.
- The devices tell each other apart by kind, "phone" and "desktop". Two devices of the same kind would stay in step too, but neither would offer the way back.

### Backblaze B2 setup

- Account in the EU Central region (Amsterdam). The region is chosen at signup and cannot be changed later.
- One private bucket, and one application key limited to that bucket. Created by the owner on 2026-12-03.
- Lifecycle setting "Keep only the last version of the file". B2 buckets always keep old versions, and the position files are rewritten often.
- The desktop reads the connection from `~/.config/leaf/b2.json`, a file that only its owner can read. The phone keeps it in the app's own storage, which no other app can read.
- The phone receives the connection as a setup code: one line that looks like a link (`leaf://setup#…`). Feather on the desktop shows it as a QR picture and gives it as text. The phone's own camera app reads the picture and opens the link in Feather; pasted on Feather's page for syncing, the text does the same. Feather itself asks for no camera. What the code carries comes after the "#", which Android leaves out of its records of opened links.

## 7. Translation design

- Selecting text shows the translation. There is no button to press.
- Into Turkish; text that is Turkish already is put into English instead (the owner confirmed the direction on 2026-12-03). This is not a setting. The source language is detected.
- For a single word, the panel also shows other meanings when Google returns them.
- Every result is cached per book, so the same selection is instant the second time.
- When there is no connection, or Google refuses, the panel says so in one line.
- The Google endpoint is unofficial. Requests are sent one at a time and only for selections, never for whole pages.
- Measured from the phone on 2026-12-02: five of five sentences were answered, in 0.3 to 0.8 seconds each. In the real reader on 2026-12-03: single words in 0.1 to 0.5 seconds.

## 8. Screens

The colours and typography are in section 14.

1. **Library.** The book being read at the top, with its name, how far in it the reader is, as a number, and when it was last read; under it the covers of the others, most recently read first, each with its name and its percentage under it (2026-12-05; the owner had first wanted covers only). The app's name stands in the corner. A book that the other device has and this one has not yet is shown paler; opening it fetches it. No progress line under the covers: the owner does not want progress bars (2026-12-03). A "+" adds a book, and on the desktop a file can also be dropped on the window. A gear opens settings. On the desktop, typing filters the grid; there is no search box. Right-click or long-press a cover to remove it.
2. **Reader.** Only the text. There was a thin progress line along the bottom edge; the owner tried it on both devices and did not want it (2026-12-03), so progress is the percentage in the bar and nothing else. Tapping the middle of the screen, or moving the mouse to the top edge, shows a slim bar for a few seconds: back, title with the percentage and chapter under it, contents, text size, light or dark. Under the mouse the bar stays for as long as the mouse does. A book appears at once when it is opened, without a fade: on the phone the first frame of a book is the costly one, and a fade only showed the text a frame later. A PDF page fills the width of the screen and does not slide sideways unless it is zoomed in. A flick carries a PDF as far as it carries an EPUB.
3. **Translation.** Appears under the selection on the desktop and as a bottom sheet on the phone. It shows the translated text only. Clicking it copies it. A note opened from a note link uses the same card.
4. **Settings.** The one page of them, behind the gear, as cards: Appearance, Syncing, Another device, and the version under them. First the theme: System, Light or Dark. The owner asked for this (2026-12-04): the button in a book's bar chooses light or dark, and there was no way to hand the choice back to the device. Then syncing: whether this device syncs, when it last did, "Sync now", and "Set up another device", which shows the setup code as a picture and gives it as text. On a device that does not sync yet there is "Paste the code" instead. The gear wears a dot while syncing fails for a reason that waiting will not mend. The target language is not a setting (decided in M4).

Automatic instead of optional:

- The theme follows the system until light or dark is chosen, in a book's bar or on the settings page. The settings page can hand it back to the system.
- In dark mode PDF pages are shown with inverted colours. How scanned pages look this way is judged by eye in M2.

## 9. Devices and test library

### Devices

- **Phone:** General Mobile GM 20 (model G301). MediaTek MT6762/MT6765 chip with eight Cortex-A53 cores, PowerVR GE8320 GPU, 4 GB RAM, 720×1560 screen at 60 Hz, 64-bit Android 11. Read from the phone on 2026-12-02.
- **Connection to the phone:** wireless debugging, because its USB cable only charges. The phone was paired with this desktop on 2026-12-02. Its address changes; `adb mdns services` finds it while Wireless debugging is switched on.
- **Desktop:** Arch Linux, KDE Plasma 6.8 on Wayland, AMD integrated graphics, 16 threads, 30 GB RAM. Two 1920×1080 monitors at 100% scale: HDMI at 75 Hz and the laptop panel at 60 Hz.

### Test library

Twenty of the owner's books in `~/Books`, surveyed on 2026-12-01. They are never copied into the repository.

**EPUB, 10 books**

- Nine are EPUB 2 and one is EPUB 3. None has copy protection. All have a table of contents.
- Seven are in English and three in Turkish. One Turkish book is labelled English in its metadata, so the label cannot be trusted.
- Size: 183,000 to 636,000 characters per book. The largest chapter file is 285 KB. The longest single paragraph is 11,166 characters.
- Content found: paragraphs, headings down to five levels, italic and bold, block quotes, numbered and bulleted lists, small text, superscripts, images (up to 25 in a book, the largest 1 MB), and tables in one book.
- Links are heavy in the non-fiction: three books have over 1,200 links each, and many of them sit next to superscript note numbers. This is why note links are in scope.
- Two books carry their own fonts. Feather ignores them and uses Literata.

**PDF, 10 books**

- 23 to 786 pages, 1 to 24 MB. None is protected. All have a text layer.
- Five appear to be scans with recognised text on top, judging by the tools that made them (Acrobat Paper Capture, ABBYY, LuraDocument). Selection in those depends on the quality of that recognition.
- Five have a table of contents.
- Page images in the scans are up to 2,007 pixels wide.

## 10. Milestones

Each milestone ends with something usable and a measurement on the phone against section 3.

### M0. Tools and the go or no-go test on the phone

- [x] Web search working in the development environment
- [x] Survey the twenty test books
- [x] Install Flutter into `~/.local/share/flutter` and the Android SDK and NDK into `~/.local/share/android-sdk` (2026-12-02; an empty test app built for Linux and for 64-bit Android)
- [x] Phone connected for debugging; model, Android 11 and 64-bit confirmed (2026-12-02)
- [x] Build the scroll test app and its runner (its record: `measurements/m0-scroll-probe.md`)
- [x] Scroll test: two real EPUBs as rich text in a lazy list and three real PDFs, two of them scans, driven by scripted swipes, with frame times recorded
- [x] Run the scroll test with Flutter's default renderer and with the Skia renderer
- [x] Decide: Flutter as it is, with its default renderer (2026-12-02)
- [x] Desktop: a window on Plasma Wayland survives resizing and moving between the two monitors; Feather runs as a native Wayland window (2026-12-02). A change of display scale was not tested: both monitors run at 100%.
- [x] Translation requests to Google from the phone build

### M1. Read an EPUB

- [x] Parser: container, package file, reading order, table of contents, cover (all ten of the owner's EPUBs parse)
- [x] Chapters to blocks: paragraphs, headings, emphasis, block quotes, lists, images, small text, superscripts, links; tables as plain rows
- [x] Reader: one scroll through the whole book, built lazily, in Literata. The list is built around the block at the top of the screen, so a book opens in the middle without laying out what comes before.
- [x] Text size and light or dark. Light and dark swap at once: a fade would set every line anew for each of its frames.
- [x] Save and restore the reading position: the line that was at the top comes back to the top, in the first frame, also after a new text size or window width
- [x] Contents panel and percentage; the bar that hides itself (brought forward from M3). The progress line that came with them was removed at the owner's wish.
- [x] Note links open in a card; other links inside the book jump, with a way back
- [x] Desktop: Page Up, Page Down, Space, the arrows, Home and End move through the book, Ctrl with + or - changes the text size, and the mouse wheel glides instead of jumping. A glide moves like something on a soft, well-damped spring: it sets off gently, and a wheel that keeps turning gives it further to go without starting it over. The first version started over at every notch, which showed as a standstill and a push each time; the owner felt it (2026-12-03).
- [x] Checked on the desktop in the real app, out of sight (`tool/headless.sh`): a book opens in 0.04 to 0.05 seconds, and 80 wheel notches drew 154 frames with one late
- [x] Measured on the phone against section 3 (`tool/measure_phone.py`, 2026-12-02): all targets met. The first run showed one wait of 131 ms: the frame in which the chapters read in the background arrived and the screen was built again. Chapters are now read the moment they are first needed, and that frame is gone.
- [x] The slow frames of a sideways drag (61 and 50 ms in the probe) do not happen in the real reader: in three runs of the sideways pattern on two books no frame took over 26 ms, and in the last run none was late while the text moved.
- [ ] Desktop: the mouse pointer changes shape over text and links. The app asks for the right shapes (tested) and GTK finds them; the warning at start comes before any shape is asked for. Still to be seen with the owner's own eyes.
- [ ] The owner tries it on both devices

### M2. Read a PDF

- [x] Viewer: continuous scroll, fit to width, the same fling as EPUB, in the same frame as an EPUB (bar, way back). On a wide window a page is at most 900 pixels wide. Pinch zoom and "no sideways movement" are pdfrx's, set as in the probe; to be tried by hand on the phone.
- [x] Adding a PDF: kept as it is, named after its file ("Author - Title" and a download site's "Title (Author) (Z-Library)" are understood), never held in memory whole
- [x] The PDF's own table of contents in the contents panel; links inside the PDF jump, with a way back
- [x] Save and restore the reading position; progress. The place is a page and a part of it, so it means the same on any screen.
- [x] Dark mode for pages: white paper becomes the dark page colour and black ink the light text colour. Pictures and covers come out as negatives; how scans look is still to be judged by eye.
- [x] Draw pages at the sharpness the screen shows, not pdfrx's default 200 dpi (measured in the probe)
- [x] Desktop: the wheel and the keys glide the pages as they glide an EPUB, also from the empty room beside the page
- [x] Slow scans: a picture of the last-read screen is shown while the book opens (on the desktop it is there after 0.06 seconds, the sharp pages of the slowest scan after 0.58)
- [x] Slow scans: drawing further ahead for fast flicks was tried and made things worse, as did drawing only what is on screen; pdfrx's default stays (`measurements/README.md`)
- [x] Measured on the phone with the two largest scans and a text PDF (2026-12-03): scrolling 98.6 to 100 of 100 with no wait over 33 ms, the place kept, pages sharp before they are reached at reading speed
- [x] Open a long PDF at the saved place: the first frame comes after 0.02 to 0.04 seconds and the picture of the last screen within 0.1. Sharp pages take 0.2 to 0.6 seconds for a text PDF and 0.7 to 1.1 for the largest scan, which misses the half second; the JPEG 2000 scan takes 3 to 7 seconds (see Risks).
- [ ] Pinch zoom, selecting text in a PDF and a tap for the bar, tried by hand on the phone
- [ ] How scanned pages look in dark mode, judged by the owner

### M3. Library

- [x] Add a book: the file picker, several at once if wanted
- [x] Add a book by "Open with" on the phone: played with adb, with the app closed and with it running (2026-12-03). From a real file manager it is still for the owner to try.
- [ ] Add a book by dropping it on the desktop window: written, cannot be played by a script, waits for the owner to try it
- [x] On adding: hash, title, author, cover thumbnail, parse. The cover is the one an EPUB names or the first page of a PDF, kept 360 pixels wide; books that have none yet get theirs when the app starts.
- [x] Cover grid, most recent first: three across on the phone, about 160 pixels wide on the desktop. No progress is shown, at the owner's wish. A book without a cover is shown by its name.
- [x] Remove a book: a long press or a right click names it and offers to
- [x] Desktop: typing narrows the covers down by title or author; Enter opens the first, Escape brings all back
- [x] The reader's slim bar that hides itself (done in M1)
- [x] Measured on the phone (2026-12-03): 0.63 seconds from nothing to the grid with twenty covers; three slightly late frames in six swipes
- Moved: the settings screen. Until translation (M4) and sync (M5) exist there is nothing to set, and an empty screen behind a gear is not wanted. It comes with the first thing it has to hold.

### M4. Translation

- [x] Selection in EPUB and PDF opens the translation: a sheet along the bottom edge on the phone, a card under the pointer on the desktop. The sheet first moved to the top for words low on the screen; the owner wants it at the bottom every time (2026-12-03). A tap on it copies it. Checked on the desktop in the real app with the real Google: English into Turkish in an EPUB, Turkish into English in a PDF.
- [x] Google client, cache per book, one-line error states. Nothing is sent while a selection is still being stretched; one request is out at a time.
- [x] Other meanings for single words: up to five of each kind of word, under the translation. They read well and stay.
- [x] In a PDF the selected text shows through its highlight (the viewer paints the highlight over the page)
- [x] Phone (2026-12-03): a long press on a word translates it in an EPUB and in a scanned PDF, in 0.1 to 0.5 seconds
- [x] Phone: selectable text costs the JPEG 2000 scan nothing that can be measured (three runs each way, `measurements/README.md`)
- [ ] A note opened from a note link in the same card as a translation (section 8), instead of today's sheet

### M5. Sync

- [x] Owner creates the B2 account, bucket and key (2026-12-03)
- [x] S3 client with request signing, checked against Amazon's worked examples and against the real bucket. The connection is in a file only the owner can read, not in the keychain (section 12)
- [x] Sync `meta`, `state`, covers and book files, including removals: played between two libraries on the desktop, against the real bucket
- [x] Open at the newest position with "Undo", in EPUB and PDF, also when the place arrives while the book lies open
- [x] Changes made without a connection are sent by the next sync; books come by themselves on Wi-Fi only
- [x] Setup code from the desktop to the phone: a QR picture, and the same as a line to paste
- [x] Phone (2026-12-03): the real Feather is installed beside "Feather test" and was set up with the code, sent to it by adb. Its first sync fetched the desktop's four books; they open where the desktop left them. A newer place arriving while a book lies open moves the page and offers "Undo", which works.
- [x] Phone: what syncing costs the scroll: nothing that shows clearly in 21 runs, also not while the whole library is being sent (`measurements/README.md`)
- [ ] Not tried: reading the code with the phone's camera, and pasting it. Neither was needed for this phone.

### M6. Finish

- [x] Signed release APK (2026-12-04): version 1.0.0, signed with a key of Feather's own, made on the desktop and kept in `~/.config/leaf/signing`, outside the repository. "Feather test" keeps the debug key.
- [x] The signing key backed up besides the desktop: a copy of the key and of what opens it is in the owner's bucket, under `keys/`, as the owner chose. `tool/bucket.dart` fetches it back. Syncing leaves that folder alone.
- [x] Linux bundle with a desktop entry: `tool/install_desktop.sh` builds Feather and installs it under `~/.local`, with the command `leaf`, a menu entry and "Open with" for EPUB and PDF. What those files open with by default is left as it was. There is one Feather at a time: starting it again brings its window forward, and a book opened with it from the file manager goes to the Feather that is running.
- [x] App icon: a leaf, the page colour on the accent green. On the phone "Feather test" has the same leaf on grey. The phone now shows the library's own colour while the app starts, not white.
- [x] Measure every target in section 3 on the phone (2026-12-04): all met, but for the JPEG 2000 scan's five to eight seconds to sharp pages, which the picture of the last screen covers
- [x] On the phone: Feather 1.0.0 with its own signature has taken the place of the one signed with the debug key, and has its books back by syncing

### M7. A design, and the name Feather

Asked for by the owner on 2026-12-04, once everything worked: the app had next to no design, and should have a name that says lightweight.

- [x] The name is Feather, in everything the owner sees: on the screens, the phone's app list, the desktop's menu, the window, the command. What is out of sight keeps the first name, so that nothing had to be installed afresh: the app's id, its folders, the `leaf` in the code and in the setup code.
- [x] Two looks drawn with the owner's books, "paper and ink" and "clean and modern"; the owner chose the first (section 14)
- [x] "Continue reading": the book read last sits at the top of the library with its cover, name, writer and percentage. The owner had first wanted covers only.
- [x] The icon is a feather
- [x] Phone (2026-12-04): how the covers scroll now that they have shadows, measured before the new look was installed there. The shadows and the folds cost 1.3 ms of the 16.7 a frame has; no frame more is missed for them (`measurements/README.md`)
- [x] Installed on both devices as version 1.1.0, over what was there
- [x] More colour (2026-12-04): grounds of their own for the book being read, the bars and the sheets; a "Continue" button on the book being read and a "Library" heading over the covers. Drawn in two strengths; the owner chose the quiet one.
- [x] The settings page redrawn: a bar, and a card each for appearance, syncing and bringing in another device. "Set up another device", which the owner did not understand, is now the card "Another device", which says what the code is for.
- [x] Version 1.2.0 installed on the desktop
- [x] No green (2026-12-05): the owner did not like it and asked for something more creative. Now the look of a book printed in two colours, with rust as the spot colour, and the colour on a screen coming from the cover of the book being read (section 14). Version 1.3.0, installed on the desktop.
- [x] Names and numbers (2026-12-05): under each cover the book's name and how far it has been read; on the book being read, when it was last read, and its percentage with the book's other details, not large in the corner, where the owner did not like it. What the words cost was measured on the desktop (`measurements/README.md`).
- [x] Ruby in place of rust (2026-12-05): the owner liked the warmth, but paper with rust looked too much like another well-known app. What has gone wrong is said in amber now, the spot colour being a red. Version 1.4.0, installed on the desktop.
- [x] One palette (2026-12-05): the paper leans towards the ruby; the ground under the book being read runs from one shade into another; the report of the syncing is a strip under its card's heading. Version 1.5.0, installed on the desktop.
- [x] Three things put right after the owner had seen them (2026-12-05): the ground under the book being read is one colour again; the names under the covers keep to one line; the report of the syncing is one line where there is room. Version 1.5.1, installed on the desktop.
- [x] The ground under the book being read made quieter (2026-12-05): nearer the page and with less of the cover's colour in it. The owner found it too bright. Version 1.5.2, installed on the desktop.
- [x] The name and the buttons at the top of the library moved in (2026-12-05), to stand inside the round corners of the card under them. Version 1.5.3, installed on the desktop.
- [x] Version 1.5.3 on the phone (2026-12-05), over 1.1.0, after measuring there what the words under the covers cost: 1.3 ms of drawing a frame and 0.03 s of start, and no frame missed for them (`measurements/README.md`). "Feather test" has 1.5.3 too.
- [x] "Feather test" taken off the phone (2026-12-07), at the owner's wish, with its twenty books and their places; the owner was told that they would go. The phone has the one Feather now. A measurement on the phone installs the measuring build again and has to give it its books again (`tool/measure_phone.py` without `--library` or `--tile`, which measure a library that is already there), and takes it off afterwards.
- [x] Renamed to Alice (2026-12-07), at the owner's wish: the name on the screens, the app's name on the phone, the desktop's menu and window, the command `alice`. Nothing else was touched: not the icon, not the look, not the hidden ids. Version 1.5.4, installed on the desktop, which no longer has the `feather` command. The phone still has Feather 1.5.3 until the owner says.
- [x] The icon kept, with its feather a little smaller (2026-12-07): 1.1 times on the desktop's tile where it was 1.2, 0.92 on the phone's grid; and the same feather, in the spot colour, before the name at the top of the library (`lib/app/feather_mark.dart`, drawn from the same shapes as the icon, which a test holds together). Version 1.5.5, installed on the desktop.
- [x] The feather before the name redrawn (2026-12-07): the icon's feather, small and in one colour, "does not look like a feather", the owner said. Now a slim quill feather with splits between its barbs, drawn for that place; 4 px from the name where it was 8, and 3 px lower. The icon keeps its own feather, which the owner likes, until the owner says otherwise. Version 1.5.6, installed on the desktop.
- [x] One feather for both (2026-12-07): the owner chose, of the three quill feathers drawn, the one with two splits on each side, and wanted it on the icon too. It is now the feather before the name, the desktop's icon and the phone's, from the same two shapes. Version 1.5.7, installed on the desktop.
- [x] Version 1.5.7 on the phone (2026-12-07), over Feather 1.5.3: the app is Alice there too, with the new feather on its icon and before its name. Started once, without errors. Not measured again: the measuring build is no longer on the phone, and on the desktop the feather cost nothing (`measurements/README.md`).
- [x] A leaf for the icon (2026-12-07): the owner did not like the feather after all. A leaf on a short stem, with its midrib and three veins to each side, the first of three drawn; on the icon and before the name, from the same two shapes (`lib/app/app_mark.dart`, `assets/icon/icon.svg`). Version 1.5.8, installed on the desktop first, as the owner asked.
- [x] Version 1.5.8 on the phone (2026-12-07), over 1.5.7: the leaf on its icon and before its name. Started once, without errors.
- [x] Ready to publish (2026-12-07): a README for strangers, with pictures drawn from books in the public domain; the MIT licence; the probe app and the concept page left out. No secret is in the files or in the history. A workflow builds the APK on GitHub, signed with the app's own key from the repository's secrets, and attaches it to a release when a version tag is pushed (`.github/workflows/release.yml`). Not run yet: the repository is not on GitHub.

## 11. Risks

| Risk | Impact | Mitigation |
|---|---|---|
| A Flutter upgrade could slow drawing on the phone's GPU. A report against Flutter 3.47 (flutter/flutter #193009) measured every scroll frame late on the same GPU. On this phone with Flutter 3.50.1 the scroll test passed: 95 to 100 of 100 refreshes got a frame while content moved. | Scrolling could start to stutter after an upgrade | Run the probe again before adopting a new Flutter version |
| Scans stored as JPEG 2000 are slow to draw: the JPEG 2000 scan takes about 0.85 seconds per page on the phone, against 0.02 for a text PDF and 0.25 for the other scan. Only one of the ten test PDFs is like this. | Such a book takes about 2 seconds to show its first screen, and blank pages appear when it is flicked through faster than it can be drawn | Draw pages at the screen's sharpness, which cut the first screen from 5.8 to 2.2 seconds in the probe and keeps pages ready at reading speed. M2: show a saved picture of the last screen while the book opens; try drawing further ahead. Rough-first drawing and converting the file were tried and rejected (`measurements/m0-scroll-probe.md`). |
| pdfrx takes every page of a PDF to be the size of the first until it has measured them, in batches, after showing the book. Where pages differ from the first, each batch shifts the pages on screen and they are drawn again. | Measured in M2: harmless for fast PDFs (sharp in 0.2 to 1.1 seconds), but the JPEG 2000 scan opened in the middle takes 5 to 7 seconds to turn sharp | The picture of the last screen covers the wait unless the reader scrolls at once. A real cure would be to give pdfrx the page sizes up front, which it has no way to take; to be raised with its author or patched if the owner minds. |
| In M2 the JPEG 2000 scan showed waits of up to 98 ms for a frame in slow drags, and text selection was suspected | Occasional stutter in that one book | Measured in M4, three runs each way: no difference between selection on and off, and no wait over 31 ms. The long waits belonged to the first opening of a book just added. Closed. |
| Flutter 3.50 changed how it draws on Wayland, and there are open reports: wrong size after a display scale change on Plasma 6.8 (#196476), freezes on resize on some compositors (#196529, #196663). On this desktop the window check passed: 264 resizes and 8 moves between the monitors. Display scale was not tested, because both monitors run at 100%. | A wrongly sized window if a monitor is ever set to another scale | Run `probe/scroll/tool/desktop_check.py` again after a scale change or a Flutter upgrade; XWayland passed too and is the fallback |
| Flutter on Linux draws 60 frames a second, also on the 75 Hz monitor | Scrolling there is a little less fluid than the monitor allows | None planned; check again with new Flutter versions |
| The Google endpoint is unofficial. Readest's code notes that Google refused its Rust network client on Android | Translation could stop working without notice | Test from the phone in M0; cache results; Gemini as fallback |
| EPUB files vary more than the ten surveyed | A book shows plainly or wrongly | Parser tests run against all the owner's EPUBs; unknown content falls back to plain text |
| Very long paragraphs are laid out in one piece. The longest in the owner's EPUBs has 7,454 characters. | A hitch when one scrolls into view | Measured in M1 with a made-up book: paragraphs of 3,000 and 6,000 characters each cost at most one frame of 23 ms as they scrolled in. Nothing to do unless a book with far longer ones turns up. |
| Scanned PDFs rely on recognised text | Selection picks up wrong or broken words | Nothing to fix in Feather; noted so it is not mistaken for a bug |
| B2 keeps every old version of a file | Stored size grows quietly | Lifecycle setting in section 6 |
| Downloads from B2 are free up to three times what is stored, each month. What happens beyond that on an account without a card is not known. | Fetching the whole library to a device a fourth time in one month might be refused | A device fetches each book once. To keep in mind before the phone app is installed afresh several times in a month. |
| The newest place wins by the two devices' own clocks | A device whose clock is wrong could take the place of the other, or lose its own | Both set their clocks from the network, and "Undo" is the way out. A clock more than 15 minutes off is refused by the storage, and the page for syncing says so. |
| B2 takes 0.2 to 1 second over each small file that is new to it | The very first sync of a library takes a minute or two | Small files go four at a time, and all of it happens away from the screen, once |
| Free tiers change | Extra setup later | Storage uses the generic S3 API, translation sits behind one interface |

## 12. Decisions made

| Topic | Decision |
|---|---|
| Name | Alice, since 2026-12-07, chosen by the owner from a list; it was Feather from 2026-12-04 and Leaf before, and still is Leaf wherever nobody looks: the app's id, its folders, the code. The owner did not want a Turkish name, and `Anna` was dropped because of Anna's Archive |
| Design | Paper and ink, as a book printed in two colours: page tones that lean towards the ruby, ink, one spot colour (ruby), and the colour of the cover of the book being read. No green (section 14) |
| Users | One person, personal use, designed for that person's comfort |
| Platforms | Linux desktop and Android only |
| Formats | EPUB and PDF |
| Top priority | Feels fast on the phone; size and memory do not matter |
| Interface | As empty as possible; no options for other tastes |
| Reading mode | Continuous scroll only; progress as a percentage |
| Technology | Flutter with its default renderer, and PDFium; confirmed by the scroll test on the phone on 2026-12-02 |
| Signups | No payment card anywhere; a phone number is acceptable |
| Sync | Backblaze B2, book files plus reading position |
| Connection | Kept in a file that only the owner can read, not in the keychain: the keychain would add a part that can ask for a password when the app starts, to guard a key that opens one bucket of books |
| Setup code | Both ways: a QR picture that the phone's own camera app reads, and the same code as text to paste |
| Translation | Google's keyless endpoint, selected text only, into Turkish by default |
| Themes | Light and dark, following the system |
| Publishing | Possibly a public GitHub repository, never a paid product; local git only until the owner says otherwise |
| Removed | Highlights, notes, whole-book translation, offline translation, page mode, provider choosers, "Look up word", in-book search, local backup |

## 13. Still open

1. **Name check.** The app was called Leaf at first, a name that is taken more than once among e-book readers ("Leaf: eBook Reader" for iOS, "OpenLeaf" on Google Play, "Leaf & Spine"). "Feather" has not been checked. It only matters if the app is published.

## 14. Design reference

The design is "paper and ink": a book printed in two colours. The owner chose it step by step, each time from pictures drawn with the owner's own books:

- 2026-12-04: paper and ink over a cooler, flatter look. Before that the app had the colours of the first concept screens and nothing else that could be called design.
- 2026-12-04: more colour, because the first version was too plain. Not harsher contrast: grounds of other colours. The quiet strength of that over a bold one.
- 2026-12-05: no green, which the owner came to dislike, and "be more creative". So the colour now comes from the books, and there is one spot colour: a rust, chosen over an ink blue and a burgundy.
- 2026-12-05: ruby in place of the rust. Warm is good, the owner said, but warm paper with rust looked too much like another well-known app.
- 2026-12-05: the paper towards the ruby. Cream beside ruby "seems odd", two palettes on one screen, so the warm tones are now a blush, and the dark ones have wine in them.

| Token | Light | Dark |
|---|---|---|
| Background | `#F6EBE9` | `#171112` |
| Reading surface | `#FBF6F5` | `#1A1415` |
| Card or panel | `#FFFCFB` | `#261E1F` |
| Border | `#E8D7D4` | `#3B2E31` |
| Ink: text, and what is pressed | `#2C2124` | `#EFE3E1` |
| Secondary text | `#705D5C` | `#AC9B9A` |
| Spot colour: ruby | `#A4133C` | `#EC5E7A` |
| Selected text background | `#F4D5DC` | `#4D2431` |
| Ground under a book whose cover has no colour | `#EFDCDA` | `#2F2225` |
| Bars: at the top of the settings, over such a book | `#F0E0DE` | `#251C1E` |
| Something has gone wrong: amber, the spot colour being a red | `#9A5B00` | `#EDB458` |

- **Two colours, as in print.** Paper; ink for the words, for buttons and for what is chosen; and the spot colour, used sparingly: the app's name, links in a book, the rule along the top of a translation, small marks, the icon.
- **The books bring the colour.** The book being read lies on a card the colour of its own cover, made pale on the light page and deep on the dark one, and quiet on both: a tint not far from the page, and the bar over its pages takes a shade of the same. The colour is the hue the cover has most of, vivid parts counting for more (`lib/library/cover_colour.dart`). It is worked out once, from a copy of the cover 24 pixels wide, when the cover is made or first seen, and kept in `colours.json`; nothing is worked out while anything moves. A cover in black, white and grey gives none, and the card is a deeper paper.
- Everything is flat colour, which costs nothing to draw. For a day the ground under the book being read ran from a lighter shade of its colour into a deeper one: the owner asked for that, and did not like what came of it (2026-12-05), though it cost nothing that could be measured (`measurements/README.md`). No gradients.
- The one thing that costs is the shadow under the covers: 1.3 ms of the 16.7 a frame has (`measurements/README.md`).
- Titles are set in the reading font, Literata: the app's name in italics, a book's name, the translation. Everything else is in Inter, 14 px base. That includes the names under the covers: Literata is too wide for a column that narrow, and Inter in its regular weight is on the screen already, so it costs the start nothing more.
- Reading font: Literata, 18 to 19 px, line height about 1.65.
- Corner radius: 10 px on controls, 14 px on cards, 18 px on the card of the book being read, 3 px on covers.
- Covers lie on the page like books: a soft shadow under them and a fold where the spine would be. On the dark page, where a shadow does not show, they have a fine edge.
- A book without a cover of its own gets one drawn: a cloth binding in one of six muted colours, none of them green, always the same for the same book, with a thin frame, the title and the writer.
- The app's name and the buttons at the top of the library stand 6 px inside the edges of the card under them, counted to where their ink begins. Flush with the card they looked further out than it, its corners being round; the owner saw that (2026-12-05) and wanted the round corners kept.
- Touch targets at least 44 px.
- Library: the book being read at the top, then a heading with a rule, then the covers at a 2:3 ratio, three columns on the phone, each with its name on one line and its percentage under it, so that the covers stand in even rows (the owner's wish, 2026-12-05; it was two lines at first). A long name is cut at its colon, and then where the line ends.
- The book being read says, under its name and its writer, how far in it the reader is and when it was last read: "34% · 2 hours ago", "yesterday", "3 weeks ago", "12 March".
- Reader: centred text column up to about 730 px wide on the desktop, full width with side margins on the phone.
- Translation panel: a card with a soft shadow under the selection on the desktop, a bottom sheet with rounded top corners on the phone, with a rule in the spot colour along its top.
- Settings: a bar, and a card for each group of things, each heading with a small picture in the spot colour. The heading is the largest thing on its card. What a card reports, such as that everything is in sync, stands under it in a strip set into the card, with a small mark; it first had a round mark larger than the heading's, which the owner found out of place. Where the card is wide enough the report is one line with a dot in it, "Everything is in sync · Last synced just now"; on the phone, where it is not, the two stand one under the other.
- The icon is a leaf, the page colour on ruby: a blade on a curved midrib with three veins to each side, and a short stem. The app's first icon was a leaf too, then came two feathers (a broad one that read as a leaf, and a quill feather the owner chose from three and then tired of). It is drawn on a grid of 100 and set on the icon's 108 grid, 56 high on the desktop's tile and 46 on the phone's, where the launcher crops the edges. The same leaf stands in the spot colour before the name at the top of the library, 24 px, 5 px from the name and 3 px below the middle of the bar (`lib/app/app_mark.dart`; a test holds the three drawings together).
- `LEAF_SHOTS=<folder> flutter test test/visual/design_test.dart` draws every screen with the owner's books, light and dark, phone and desktop.
