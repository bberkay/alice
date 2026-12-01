# Leaf: e-book reader plan

**Leaf** is a personal e-book reader for Linux and Android with cloud sync and translation, costing nothing to run.

Last updated: 2026-12-01

## 1. Goal

One reader app, used by one person on two devices. Open a book on the phone and continue on the desktop at the same place. Select a sentence and see it translated. No server to run and no monthly bill.

**Top priority: lightweight.** Small install, fast start, low memory. When two choices conflict, the lighter one wins, even if it means using young or experimental technology.

## 2. Scope

### In

- Open EPUB and PDF files
- Library screen with covers and reading progress
- Light and dark mode
- Translate selected text (word, sentence or paragraph) with DeepL
- Sync book files and reading position through Cloudflare R2
- Linux desktop and Android
- Interface in English only

### Out (decided)

- Highlights and notes
- Whole-book translation
- Interface languages other than English (no localization system)
- Accounts, multi-user features, a backend server
- Windows, macOS, iOS
- Offline translation models

## 3. Lightweight targets

These are estimates, not measurements. Measure at the end of each milestone and adjust.

| Measure | Target |
|---|---|
| Install size | Under 10 MB on each platform |
| Cold start to library | Under 0.5 seconds on the desktop, under 1 second on the phone |
| Open a book | Under 0.5 seconds |
| Memory while reading | Under 60 MB, aiming for 40 MB |
| Background activity | None; sync runs only on open, close and manual request |

Where memory goes in a reader, and how each part is kept small:

- **Page images.** One full-screen page is about 10 MB on a phone and 15 MB on a large monitor. Keep only the current page and the next one; drop the rest.
- **Graphics driver.** A GPU context often costs tens of MB by itself. Leaf draws on the CPU, which is enough for mostly static pages.
- **Rendering engine.** No browser engine and no large C library; small pure-Rust parts only.
- **Book data.** Read chapters on demand from the file instead of loading the whole book.
- **Covers.** Stored as small thumbnails and decoded only when visible.
- **Everything else.** No database engine, no localization tables, no analytics, no auto-updater, few dependencies.

## 4. Technology stack

Everything is written in Rust and compiled into one binary per platform.

| Layer | Choice | Maturity | Role |
|---|---|---|---|
| Language | Rust | Stable | The whole app |
| Interface | Slint with its software renderer | Stable; Android support is newer | Native UI drawn on the CPU, no GPU needed |
| PDF | hayro | Experimental | Pure-Rust PDF renderer, CPU only |
| EPUB | Own small layout engine on Parley | To be built | Lays out chapter text; handles novels, not complex layouts |
| Local data | Plain JSON files | Simple | Same layout as the cloud bucket, no database |
| Sync and storage | Cloudflare R2 (S3 API) | Stable | Book files and small JSON state files |
| Translation | DeepL API Free | Stable | Selected text only |
| Credentials | System keychain | Stable | Secret Service on Linux, Keystore on Android |
| Packaging | APK, AppImage or Flatpak | Stable | Installed directly, no app stores |

Free allowances at the time of planning: R2 gives 10 GB of storage, DeepL gives 500,000 characters a month.

### Why these choices

- **Slint software renderer** instead of a GPU renderer: avoids graphics driver memory, and a reader repaints rarely. Slint can also repaint only the part of the screen that changed.
- **hayro** instead of MuPDF for PDF: no C library to cross-compile for Android, a smaller binary, and a permissive licence. It is young, so some PDFs may render incorrectly.
- **Own EPUB layout** instead of MuPDF or a browser engine: an EPUB novel is mostly paragraphs, headings, emphasis and a few images. Laying that out directly is far lighter than a full HTML engine, and because Leaf places every word itself, it knows where each word is, which makes text selection for translation simple.
- **JSON files** instead of SQLite: the library is dozens of books, not thousands. The local folder mirrors the bucket, so sync is a file comparison.

### Fallbacks

Each experimental part has a proven replacement that can be swapped in without changing the rest.

| If this fails | Switch to | Cost |
|---|---|---|
| hayro renders your PDFs badly | MuPDF | Larger binary, C build for Android, AGPL licence |
| Own EPUB layout cannot handle your books | MuPDF, or Blitz (a young Rust HTML/CSS engine) | More memory; Blitz currently needs a GPU |
| Slint blocks progress on Android | Flutter for the interface | About 15 to 20 MB more, second language |
| Software rendering feels slow on the phone | Slint's FemtoVG renderer (OpenGL) | More memory |

## 5. Architecture

```
+-----------------------------+
| Slint UI (.slint files)     |  library, reader view, settings, themes
+-----------------------------+
| Rust app                    |
|  - library   (JSON files)   |
|  - pdf       (hayro)        |
|  - epub      (own layout)   |
|  - sync      (S3 client)    |
|  - translate (DeepL)        |
+------+---------------+------+
       |               |
  Cloudflare R2     DeepL API
```

- The app is local-first: everything works offline, sync runs on top.

## 6. Data and sync design

### Book identity

Each book is identified by the SHA-256 hash of its file, so both devices agree on which book is which without a server.

### Layout, the same locally and in the bucket

```
books/<hash>.epub | .pdf      the book file
covers/<hash>.jpg             cover thumbnail
state/<hash>.json             reading position and timestamp
library.json                  list of books and metadata
```

Local only: `settings.json` (theme, font size, target language) and `translations/<hash>.json` (translation cache per book).

### Reading position

- EPUB: chapter plus character offset, not a page number, because pages differ per screen size.
- PDF: page number plus scroll offset.

### Sync rules

- Push the position when a book is closed or the app goes to the background.
- Pull when the app starts and when a book is opened.
- Conflict rule: the newest timestamp wins. If the remote position is further ahead, offer "jump to where you left off on your other device".
- Book files upload once and download on demand, with a Wi-Fi-only option on Android.
- Changes made offline are queued and sent when the network returns.

## 7. Translation design

- The interface is English only. The translation target language is a separate setting (for example English to Turkish).
- The DeepL API key is pasted in settings and stored in the system keychain.
- Selecting text shows a panel with the translation plus Copy and Look up word.
- Every result is cached locally, so re-reading never spends characters twice.
- Settings show a usage meter from DeepL's usage endpoint.
- When the monthly cap is reached, show a clear message. Nothing is charged on the free plan.

## 8. Screens

Concept mockups are on the design canvas (library, reader with translation, sync settings, dark mode).

1. Library: cover grid, continue-reading card, search, add book, sync status
2. Reader: text, table of contents, text size, theme switch, progress bar
3. Translation panel: appears on text selection
4. Settings: sync (R2 credentials), translation (DeepL key, target language, usage), appearance

## 9. Milestones

Each milestone ends with something usable and a measurement against section 3.

### M0. Setup and proof

- [ ] Create Cloudflare account, R2 bucket and a token scoped to that bucket
- [ ] Create DeepL API Free account and key
- [ ] Install Rust and the Android toolchain
- [ ] Empty Slint window with the software renderer on Linux and on an Android phone
- [ ] Render ten of your own PDFs with hayro and check them by eye
- [ ] Decide: keep each experimental part or take its fallback

### M1. Read a book on Linux

- [ ] PDF: show pages, zoom, page turning
- [ ] EPUB: unzip, read the chapter list, parse chapter text
- [ ] EPUB layout: paragraphs, headings, italics and bold, images, adjustable text size
- [ ] Table of contents and progress bar
- [ ] Text selection in EPUB

### M2. Library

- [ ] Import files, compute hash, extract title, author and cover
- [ ] `library.json` and the library grid
- [ ] Remember and restore reading position locally
- [ ] Light and dark themes for the app and the reading surface

### M3. Android

- [ ] Build the app for Android
- [ ] File import through the Android file picker
- [ ] Touch gestures: tap and swipe to turn pages
- [ ] Phone layouts for library and reader

### M4. Sync

- [ ] S3 client, credentials in the keychain
- [ ] Sync settings screen with connection test
- [ ] Sync reading position (state files)
- [ ] Sync book files and covers, download on demand
- [ ] Offline queue and Wi-Fi-only option

### M5. Translation

- [ ] Text selection in PDF using glyph positions from hayro
- [ ] DeepL client, translation panel, cache
- [ ] Usage meter and cap handling

### M6. Polish

- [ ] Package as APK and AppImage or Flatpak
- [ ] Measure install size, start time and memory against section 3
- [ ] Back up and restore of the local folder

## 10. Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Building an EPUB layout engine is real work | Slower M1; books with tables or complex styling look plain | Support only what novels need; MuPDF or Blitz as fallback |
| hayro is experimental | Some PDFs render wrong; text positions for selection are unconfirmed | Test with your own PDFs in M0; MuPDF as fallback |
| Software rendering on a high-resolution phone | Page turns and scrolling may not feel smooth | Test in M0; switch renderer if needed |
| Slint has a small ecosystem on Android | File picker, keychain and gestures need manual work | Prove them in M0 and M3; Flutter as fallback |
| Free tiers change or need a card at signup | Extra setup, possible cost later | Sync uses the generic S3 API, so the provider can be swapped |
| DeepL monthly cap | Translation pauses until next month | Cache results; selections only |

## 11. Decisions already made

| Topic | Decision |
|---|---|
| Name | Leaf |
| Users | One person, personal use |
| Platforms | Linux desktop and Android only |
| Formats | EPUB and PDF |
| Top priority | Lightweight: size, speed, memory |
| Technology | No preference; newer or experimental parts are acceptable |
| Hosting | No self-hosting; free cloud tiers with the user's own keys |
| Sync | Cloudflare R2, book files plus reading position |
| Translation | DeepL API Free, selected text only |
| Interface language | English only |
| Themes | Light and dark |
| Removed | Highlights, notes, whole-book translation, offline translation |

## 12. Open questions

Nothing below has been decided. Each item has a suggested default so work can continue; confirm or change them before building the part they affect.

### About you and your setup

1. **Programming experience.** Do you know Rust? Never answered. Default: assume Rust is new, keep code simple and well commented.
2. **Linux environment.** Which distribution and desktop, Wayland or X11? Default: support both through Slint's standard windowing.
3. **Android device.** Which phone and Android version, and what minimum version to support? Default: Android 10 and newer.
4. **Your library.** Mostly novels, or also technical books, scanned PDFs, comics? This decides how much the EPUB layout engine must handle. Default: novels and ordinary text PDFs.
5. **Will the app ever be shared or open-sourced?** This decides how much the licences matter. Default: personal only.

### Scope details never discussed

6. **"Look up word" button.** It appears in the mockups but was never requested, and no dictionary source is chosen. Default: remove it.
7. **Search.** The mockups show library search. Is search inside a book needed? Default: library search yes, in-book search later.
8. **Table of contents and text size controls.** Shown in the mockups, never confirmed. Default: keep both.
9. **Reading mode.** Pages or continuous scrolling for EPUB? Default: pages, tap or swipe to turn.
10. **Theme behaviour.** Follow the system theme or a manual switch? A sepia theme? Default: follow the system with a manual override, no sepia.
11. **Dark mode for PDFs.** Invert page colours, or leave PDFs as they are? Default: optional invert.
12. **PDF features.** Zoom and pan are assumed. Fit-to-width? Two-page view on desktop? Default: zoom, pan and fit-to-width only.
13. **Reading font.** Bundle a font (the mockups use Literata, which adds to install size) or use system fonts? Default: bundle one reading font, system font for the interface.
14. **Removing books.** Does deleting a book on one device delete it everywhere? Default: yes, after a confirmation.
15. **Editing book details.** Can title, author or cover be changed by hand? Default: no.
16. **Other formats.** MOBI, AZW3, CBZ, TXT? Default: none.

### EPUB layout engine

17. **Supported content.** Default: paragraphs, headings, bold and italic, block quotes, lists, images, links between chapters. Not supported at first: tables, footnote pop-ups, embedded fonts, publisher CSS, right-to-left text, vertical text.
18. **Typography.** Justified text and hyphenation? Default: left-aligned, no hyphenation, revisit later.
19. **Position format.** Default: chapter index plus character offset.
20. **Fallback trigger.** How many of your books must render acceptably before keeping the custom engine instead of MuPDF? Default: nine of the first ten tested.

### Sync

21. **Accounts.** Cloudflare R2 and DeepL API Free may ask for a payment card at signup. Not verified.
22. **Entering credentials on the phone.** Typing long keys is painful. Default: paste from the clipboard; later, show a QR code on the desktop that the phone scans.
23. **Two devices changing `library.json` at once.** Default: use conditional writes (ETags) and retry on conflict.
24. **Encryption.** Should book files be encrypted before upload? Default: no, rely on the private bucket.
25. **Sync timing.** Default: on app start, on opening and closing a book, and on a manual "Sync now". No background sync.
26. **Download behaviour.** Default: books download when opened, Wi-Fi only on Android unless overridden.
27. **Linux keychain.** Some minimal desktops have no Secret Service. Default: fall back to a config file readable only by the user, with a warning.

### Translation

28. **Target language.** Assumed Turkish from the mockups, never confirmed. Default: a setting, initially Turkish.
29. **Source language.** Default: let DeepL detect it.
30. **Selection behaviour.** Default: double-click or long-press selects a word, drag extends, the panel opens on release.
31. **Selection in PDFs.** Depends on question 34. Default: ship EPUB translation first.

### Technology, unverified

32. **Versions.** Current versions and health of Slint, hayro, Parley and the S3 client have not been checked.
33. **Slint software renderer on Android.** Not tested for availability or smoothness.
34. **hayro text positions.** Not confirmed that it exposes glyph positions for selection.
35. **hayro quality.** Not tested on real PDFs.
36. **Turkish text rendering.** Not confirmed that the chosen renderer shapes and displays Turkish characters correctly.
37. **Licences.** Slint, hayro, Parley and the bundled font need a check before any distribution.
38. **Lightweight targets.** The numbers in section 3 are estimates.

### Project setup

39. **Repository.** Where is the code hosted, public or private? Default: private Git repository.
40. **Structure.** Default: one Cargo workspace with crates for the app, EPUB engine, sync and translation.
41. **Testing.** Default: unit tests for EPUB parsing, position handling and sync conflict rules; rendering checked by eye.
42. **Linux packaging.** AppImage or Flatpak? Default: AppImage.
43. **Android signing.** A signing key is needed even for a personally installed APK. Default: a local debug-style key, backed up.
44. **App icon.** Not designed.
45. **Name check.** "Leaf" has not been checked against existing apps. It only matters if the app is ever published.

## 13. Design reference

The mockups live on a design canvas that Claude Code cannot open, so the values are repeated here. The mockups were not checked in a rendered preview.

| Token | Light | Dark |
|---|---|---|
| Background | `#F5F6F4` | `#121513` |
| Reading surface | `#FBFAF7` | `#121513` |
| Card or panel | `#FFFFFF` | `#1B1F1D` |
| Border | `#DDE0DB` | `#2A302C` |
| Text | `#1A1D1B` | `#E8EBE7` |
| Secondary text | `#515953` | `#A3ABA5` |
| Accent | `#0E6B5B` | `#5CC4AE` |
| Selected text background | `#CFE5DF` | `#1F4A42` |

- Interface font: Inter or the system sans-serif, 14 px base.
- Reading font: Literata or another serif, 18 to 19 px, line height about 1.65.
- Corner radius: 10 px on controls, 14 px on cards.
- Touch targets at least 44 px.
- Desktop library: left sidebar (sections, format filter, sync status), cover grid, continue-reading card on top.
- Phone library: three-column cover grid, bottom bar with Library and Sync.
- Reader: slim top bar (back, title, contents, search, text size, theme), centred text column up to about 730 px wide, thin progress bar at the bottom.
- Translation panel: a card under the selected paragraph on desktop, a bottom sheet on the phone; shows language pair, provider and the translated text.
