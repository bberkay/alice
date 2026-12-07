# Measurements on the phone

The app was called Feather when these were measured, and is called Alice since 2026-12-07; the numbers keep the old name.

Made with `tool/measure_phone.py`, which installs the measuring build as its own app ("Feather test"), adds books to it and plays scripted swipes. The files here hold sizes and times, never titles or text.

The phone: G301, Android 11, 720 by 1560 at 60 Hz, PowerVR GE8320.

## M1: EPUB, 2026-12-02

`m1.json` is the largest of the owner's EPUBs (3.0 MB) and one of middling size (0.4 MB), each opened four times and scrolled with one pattern per opening. `m1-long.json` is a made-up book with paragraphs of 1,500 to 12,000 characters.

| Measure | Result |
|---|---|
| Cold start, ten books in the library | 539 to 558 ms as Android counts it; Feather's first frame 190 to 200 ms after its own start |
| Adding a book | 0.30 to 0.94 seconds each; all ten were added |
| Opening a book, from the tap to the text on screen | 133 and 177 ms the first time after the app starts; 29 to 40 ms after that |
| Slow drags, the way a page is read | 99.6 and 99.8 of 100 refreshes got a frame while the text moved |
| Fast flicks forward | 99.8 and 100 |
| Fast flicks back | 100 and 100 |
| Diagonal and sideways drags | 100 and 100 |
| Longest wait for a frame while the text moved | 33 ms |

What the slow frames were:

- **The first frame of a book.** It reads the chapter, builds the screen and draws every letter shape for the first time: 72 to 89 ms of building and 51 to 76 ms of drawing the first time after the app starts, about 25 and 6 ms after that. This is the opening time above.
- **Single late frames while moving.** One to seven per pattern, each 16 to 29 ms of drawing with nothing new built in them.
- **Gone: the frame in which the rest of the book arrived.** In the first run, the chapters read in the background arrived about a second after opening and the screen was built again in one frame of 58 ms building and 74 ms drawing; once it fell in the middle of a drag, a wait of 131 ms. A chapter is now read the moment something in it is first needed, so nothing is built again later.
- **Long paragraphs.** In the made-up book a paragraph of 3,000 characters cost one frame of 23 ms as it scrolled in, and no frame of that run took longer, the one of 6,000 characters included. Whether the run got as far as the paragraph of 12,000 is not certain, so that length counts as not measured. The longest paragraph in the owner's EPUBs has 7,454 characters.
- **Sideways drags.** The two slow frames the probe showed (61 and 50 ms) do not happen in the real reader.

## M2: PDF, 2026-12-03

`m2.json`: the two largest of the owner's PDFs, both scans (24 MB, and 17 MB with every page stored as JPEG 2000), and a text PDF (0.7 MB); each opened five times, four with a pattern of swipes and once left alone. The largest EPUB was measured again alongside and had not changed.

| Measure | Text PDF | 24 MB scan | JPEG 2000 scan |
|---|---|---|---|
| Adding the book | 0.12 s | 1.9 s | 1.3 s |
| First frame after the tap | 15 to 38 ms | 20 to 30 ms | 21 to 42 ms |
| Picture of the last screen, when there is one | 7 to 69 ms | 13 to 81 ms | 7 to 99 ms |
| Pages sharp | 0.22 to 0.56 s | 0.73 to 1.06 s | 3.4 s at the first page, 5.2 to 7.3 s further in |
| Refreshes that got a frame while pages moved | 99.8 to 100 of 100 | 98.8 to 100 | 98.6 to 100 |
| Longest wait for a frame while pages moved | 30 ms | 33 ms | 33 ms |
| Longest stretch with a page on screen not sharp: slow drags | 22 ms | 31 ms | 28 ms |
| The same, fast flicks forward | 22 ms | 27 ms | 4.4 s |
| Place after opening and leaving without a touch | kept | kept | kept |

Cold start with twenty books in the library: 541 to 586 ms. Adding the ten PDFs took 0.03 to 1.9 seconds each.

What was learnt:

- **A stretch of one frame is none.** The viewer counts a page as not sharp from the moment it moves until that frame is painted, so about 20 to 30 ms is the floor.
- **The JPEG 2000 scan opens slowly in the middle, and that is the viewer's doing.** It takes every page to be the size of the first until it has measured them, which it does in batches after showing the book. In this scan the pages are not the size of the cover, so every batch shifts the pages on screen and they are drawn again, at 0.85 seconds a page. Reading links from pages and loading their text were switched off to see: no difference. Drawing only what is on screen: 2.6 seconds at the first page instead of 3.4, the same 6 to 7 further in, and blank stretches of a second in slow drags, so it was not kept. Drawing two and a half screens ahead: no better at the start, 10.7 seconds further in, and 5.8-second stretches in flicks, so not kept either.
- **The picture of the last screen covers that wait.** It is taken when the pages have been at rest for a moment and again on leaving the book, and is on screen within a tenth of a second. Someone who scrolls at once after opening this one scan still sees blank pages for some seconds.
- **Fast flicks outrun this scan**, as in the probe: nothing can draw its pages faster than PDFium does.
- **Selecting text may cost this scan some smoothness.** In four runs with text selection on, the longest wait for a frame in slow drags was 31, 49, 54 and 98 ms; in one run with it off, 21 ms. One run is not proof. To be looked at in M4, where selection matters.

## M3: the library, 2026-12-03

Twenty books, ten of each kind, shown as a grid of covers. Measured by hand with adb, three starts and six swipes.

| Measure | Result |
|---|---|
| Cold start to the grid | 630 to 637 ms as Android counts it; Feather's first frame 195 to 205 ms after its own start |
| The first frame of the grid | 11 to 13 ms of building, 35 to 41 ms of drawing |
| Slow frames in six swipes up and down the grid | three, of 17, 19 and 38 ms |
| Making the twenty covers, once, after the update that brought them | about half a minute in the background; during it the start took 0.72 seconds and two frames of a swipe took about 100 ms |
| A book handed over by "Open with", app closed | added and open 0.16 seconds after the app's start |
| The same with the app running | added and open |
| Removing a book by a long press | gone from the grid and from storage |

"Open with" was played with a file in the app's own folder and an intent sent by adb. A real file manager hands over a link to the file instead of the file's place, which goes down the same path in the app but was not tried.

## M4: translation, 2026-12-03

Played on the phone with long presses sent by adb, in an English EPUB and in the JPEG 2000 scan, against the real Google.

| Measure | Result |
|---|---|
| A word in the EPUB, first request of the session | 460 ms |
| The next word in the EPUB | 111 ms |
| A word in the scanned PDF | 261 ms |
| The same selection again | no request: kept in the book's own store |

What selectable text costs the JPEG 2000 scan, which earlier runs had left in doubt: slow drags through it, three times with text selection on and three times with it off, in the library as it stood.

| Text selection | Refreshes that got a frame | Longest wait for a frame |
|---|---|---|
| on | 100, 100, 100 of 100 | 18, 18, 18 ms |
| off | 100, 99.8, 100 of 100 | 18, 31, 18 ms |

No difference. The waits of 49 to 98 ms seen in M2 came in the first opening of a book just added to an empty library, with selection on or off, and not from selecting.

A touch that adb sends arrives without saying what made it, and Flutter lets only a finger or a pen select text. The measuring build counts such touches as fingers; the normal build is not changed.

## M5: sync, 2026-12-03

On the desktop first: two libraries stood in for the two devices, each in a run of the real app out of sight, against the real bucket. They kept to a folder of their own there, with a made-up EPUB and a made-up PDF, and the folder was deleted afterwards.

| Measure | Result |
|---|---|
| A sync with nothing to settle | 0.17 to 0.25 s |
| The place of the book being read, sent by itself | 0.7 s |
| The first sync of a device with two new books | 1.5 to 5.5 s |
| One small file that is new to the storage | 0.2 to 1.0 s |
| One small file read | 0.06 s |
| 3 MB sent, and fetched | 1.0 s, 0.5 s |
| Closing the window with a place not yet sent | the window waits 0.8 s for it |

What was played, and came out right:

- Two books added on one device came to the other with their covers, and opened there where the first had left them.
- Each device read on in both books in turn. The other then opened them at the newer place and offered "Continued from the phone · Undo"; taking the offer went back to its own place, which then counted as the newest. The same in the EPUB and in the PDF.
- With a book lying open on one device while the other read on in it, the next sync moved the open book to the new place, with the same offer.
- A book removed on one device, after the question, was gone from the other and from the storage, but for its details.
- A window closed by the desktop's own means, four seconds after scrolling, sent the place before the app went.

All of it ran in the isolate that syncing has to itself.

### On the phone

"Feather test" was given a folder of its own in the bucket, which was deleted afterwards. Its library is the twenty books, 81 MB.

| Measure | Result |
|---|---|
| The phone sending its whole library over Wi-Fi | about 35 s |
| A sync with nothing to settle | 0.3 to 0.7 s, now and then over 1 s |
| The real Feather, new on the phone: the desktop's four books, 20 MB | covers after 3 s, every book within 28 s |
| Back in the app with a book open and a newer place in the storage | the page had moved 0.5 s later, with the offer to undo |
| Taking that offer | back where the phone was, and that place sent as the newest |

What syncing costs the scroll: slow drags through the JPEG 2000 scan, the book that is hardest on this phone, with syncing on and with it off. Each run is a fresh start of the app, the book opened, six drags, the book closed. Given as refreshes that got a frame, of 100, and the longest wait for a frame.

| Runs | Syncing on | Syncing off |
|---|---|---|
| Three and then four, one after the other | 98.6, 99.5, 98.9; waits 65, 33, 49 ms | 99.5, 100, 99.5, 99.5; waits 33, 21, 33, 33 ms |
| Three pairs, taking turns, on first | 97.6, 99.3, 98.9; waits 163, 33, 49 ms | 99.8, 99.1, 99.5; waits 33, 33, 49 ms |
| Four pairs, taking turns, off first | 99.6, 100, 99.8, 99.6; waits 33, 21, 31, 33 ms | 99.5, 99.3, 99.6, 99.6; waits 33, 33, 33, 33 ms |
| One, while the phone was sending its whole library | 99.6; wait 33 ms | |

And through an EPUB: 99.6, 99.2, 98.8, 98.9 with syncing on (waits 31, 33, 49, 49 ms), 98.6, 99.0, 98.8 with it off (waits 49, 33, 33 ms). Opening took the same either way: 40 to 61 ms on and 39 to 58 ms off for the scan, 164 to 184 ms on and 166 to 184 ms off for the EPUB.

Taken together the runs with syncing on average 99.2 and those with it off 99.5, and four of the ten with it on had a wait of 49 ms or more, against one of the eleven without. That is not nothing, but it has no cause that could be found: in every run the only syncing was one sync as the book opened and one as it closed, none while the page moved, and the run made while 81 MB were being sent shows no trace of it. The last batch, the one made with most care, shows no difference. It is put down to the scatter between runs, and is the first thing to measure again should scrolling ever seem less even with syncing on.

Since these runs the sync at opening is left out when one ran in the 20 seconds before, as it had in every run here: the app coming to the front has synced already.

The runs moved the places of six books in "Feather test", four of them not meant to be touched: the cover that is tapped is found by its position, and the order of the covers changes as books are read. Two were put back exactly, from the versions the bucket still had, and two by what the same drags had moved the others, to within a third of a page. From now on such runs keep to the first cover, which stays first.

## M6: the finished app, 2026-12-04

Every target of the plan's section 3, on the phone, with the app as it is installed: version 1.0.0, in the library of twenty books, with syncing on. Each book was brought to the first cover and played there, and the places were put back afterwards through a sync, as the day before. The numbers are in `m6.json`.

| Measure | Target | Result |
|---|---|---|
| Cold start to the grid of twenty covers, four times | about 1 s | 0.65, 0.66, 0.66, 0.67 s as Android counts it; the app's own first frame after 0.21 s |
| Opening an EPUB at its place | under 0.5 s | 0.16 and 0.17 s the first time after the app starts; 0.03 to 0.04 s after that |
| Opening a PDF at its place | under 0.5 s | the last screen within 0.02 to 0.05 s; sharp pages after 0.4 to 0.7 s, and after 4.7 to 8.0 s in the JPEG 2000 scan |
| Scrolling an EPUB, two books, four ways each | 95 of 100 on time, no wait over 50 ms | 98.7 to 100; longest wait 18 to 33 ms |
| Scrolling a PDF, two books, four ways each | the same | 98.6 to 100; longest wait 17 to 49 ms |
| A PDF opened and left alone | the same place afterwards | kept, both books |
| A tap on the page, six times | under 0.1 s | 57 to 68 ms until the bar starts to move |
| Translating a word by a long press | under 1 s; at once from the cache | 0.23 s and 0.72 s; 0 ms for a word asked for before |

The one miss is the known one: the JPEG 2000 scan takes five to eight seconds to turn sharp, during which the picture of its last screen is shown. The wait of 49 ms was one frame in one run of the 6.9 MB PDF, just inside the target.

Never waiting on the network could not be played on the phone, whose only link to the desktop is its Wi-Fi. On the desktop, with a storage that never answers, the first frame came after 25 to 35 ms and a book opened in 33 to 41 ms, the same as without syncing (32 to 35 ms and 32 to 36 ms); the sync gave up after 8 seconds, behind the app. With a storage whose name leads nowhere it gave up after 14 ms.

Also played on the desktop, out of sight: Feather started a second time while it ran left the first as the only one and was gone after 22 ms; started with a book, it handed the book to the one that ran, which added and opened it, and the book's file was left where it was.

## M7: the new look, 2026-12-04

The library got a design: the book being read at the top, covers with a soft shadow and a fold, titles in Literata. Whether that costs the phone anything was measured before it was installed there, in "Feather test" with its twenty books. One build drew the covers both ways, with a switch: lying on the page, with shadow and fold, or flat as before.

The covers were flicked up and down three times each way and then dragged slowly, three times each way.

| Covers | Refreshes that got a frame, of 100 | Longest wait for a frame | Drawing a frame, middle and nine in ten |
|---|---|---|---|
| lying, with shadow and fold | 99.0, 99.7 | 31, 31 ms | 8.7 and 9.9 ms |
| flat | 99.7, 99.7, 99.0 | 31, 33, 33 ms | 7.4 and 8.3 ms |

The shadows and folds cost 1.3 ms of the 16.7 ms a frame has, and no more frames are missed for them. A third run with shadows was lost to an install that hung.

Cold start to the grid of twenty covers, five times: 0.61, 0.63, 0.63, 0.62, 0.62 s as Android counts it, against 0.65 to 0.67 s before. The app's own first frame took 0.24 s where it had taken 0.21: the reading face is now needed at once, for the app's name and for the title of the book being read.

Starts measured straight after an install are slower, about one second, and say nothing: the phone has yet to settle the new app. The five above were measured after that.

## The words under the covers, 2026-12-05

The library got the name of each book and its percentage under its cover. What that costs was measured on the desktop, out of sight (`tool/headless.sh`), with one build that draws the shelf both ways: as it is, and without the words (the switch `nocaptions`). Twenty books, five covers across, the covers wheeled down and up five times; six runs each way, in turn.

| | With the words | Without |
|---|---|---|
| Building a frame, the middle one | 0.25 ms | 0.25 ms |
| Building a frame in which a new row of five comes in (the ten heaviest) | 1.42 ms | 1.01 ms |
| Drawing a frame, middle and nine in ten | 1.97 and 2.35 ms | 1.77 and 2.23 ms |
| The first frame after the start, fourteen starts each | 77 ms in the middle, 65 to 98 | 71 ms in the middle, 61 to 96 |

So the words cost a fifth of a millisecond of drawing in every frame, and four tenths of one of building when a row comes in, of the 16.7 a frame has; and perhaps 6 ms of the start, which is within what the starts differ by anyway.

Three things kept it that small:

- The words are in Inter's regular weight, which the first screen uses already. In the medium weight the first frame took 86 ms against 73: a weight that is nowhere else on the screen has to be made ready first.
- The covers lost the label that came up under the mouse, now that the name stands under each, and each book has one thing listening for taps and presses where it had two.
- The room under a cover is the same whether a book has been opened or not, so that nothing is measured twice when a percentage appears.

Not measured on the phone, which still has version 1.1.0. It is four to five times slower, and has three covers in a row, not five: by that reckoning about 1 ms more of drawing in a frame that now takes 9 to 10, about 1 ms more of building when a row comes in, and 0.03 s more of start. That is a reckoning, not a measurement; the measurement is further down.

## The ground that runs from one shade into another, 2026-12-05

The card of the book being read got a ground that runs from a lighter shade of the cover's colour into a deeper one. Measured the same way: one build, with a switch (`plainbanner`) that makes the ground one colour again; the shelf moved a few pixels down and up, so that the card stayed on screen throughout; about 660 frames a run, six runs each way, in turn.

| | Running from one shade into another | One colour |
|---|---|---|
| Drawing a frame, the middle one | 1.83 ms | 1.83 ms |
| Drawing a frame, nine in ten | 2.11 ms | 2.18 ms |
| Drawing a frame, on average | 1.85 ms | 1.84 ms |
| Building a frame, the middle one | 0.36 ms | 0.36 ms |

No difference that these runs can tell from none. It is one rectangle, filled by the graphics card either way. Not measured on the phone.

The owner did not like how it looked, and it was taken out again the same day; the switch went with it.

## The words under the covers, on the phone, 2026-12-05

Measured before version 1.5.3 went onto the phone, in "Feather test" with its twenty books: the covers flicked and dragged as for M7, three runs with the words under the covers and three without (the switch `nocaptions`), in turn, after one run that let the colours of the covers be found. Then the starts, once the phone had settled the new app. The numbers are in `m7-captions.json`.

| | With the words | Without |
|---|---|---|
| Refreshes that got a frame, of 100 | 100, 100, 99.8 | 99.8, 100, 99.6 |
| Longest wait for a frame | 20, 20, 31 ms | 31, 19, 31 ms |
| Drawing a frame, middle and nine in ten | 9.2 and 10.3 to 10.6 ms | 7.9 and 8.7 to 8.9 ms |
| Building a frame, middle and ninety-nine in a hundred | 1.2 and 5.2 to 6.1 ms | 1.3 and 2.4 to 2.6 ms |
| Cold start as Android counts it | 636 to 659 ms, ten times | 625 to 661 ms, six times |
| The app's own first frame | 263 to 275 ms | 237 to 248 ms |

The words cost 1.3 ms of drawing in every frame, of the 16.7 a frame has, and 3 ms of building when a row comes in. No frame more is missed for them: one in three runs with them, three in three runs without. The start is 25 ms later by the app's own count; by Android's the two cannot be told apart.

Against version 1.1.0, which the phone had (M7): drawing a frame took 8.7 and 9.9 ms and takes 9.2 and 10.4; the start took 0.61 to 0.63 s and takes 0.64 to 0.66; the first frame took 0.24 s and takes 0.27.

The reckoning from the desktop had said about 1 ms of drawing and 0.03 s of start. It was near enough.

Feather 1.5.3 was then installed over 1.1.0 and started once, without errors.

## The feather beside the name, 2026-12-07

The library's header got a feather before the name, drawn by a painter from the icon's own shapes. Measured on the desktop, out of sight, as the words under the covers were: the shelf wheeled down and up five times, six runs.

| | With the feather | Before it |
|---|---|---|
| Drawing a frame, the middle one | 1.94 ms | 1.97 ms |
| Drawing a frame, on average | 2.00 ms | 2.00 ms |
| Building a frame, the middle one | 0.24 ms | 0.25 ms |

No difference. The header does not move while the covers scroll, so it is not drawn again. Not measured on the phone.

## Alice everywhere, 2026-12-07

The app took the name Alice in everything, the hidden parts too: the app id is `io.github.bberkay.alice`, the library is in `~/.local/share/alice` and the settings in `~/.config/alice`. The phone treats a new app id as a new app, so the new Alice was installed beside the old one, connected to a new bucket with a setup code, and the old one uninstalled. The reading places were brought over first: the old app on the phone was opened once to send its latest, and the desktop had them all.
