# Measurements on the phone

Made with `tool/measure_phone.py`, which installs the measuring build as its own app ("Leaf test"), adds books to it and plays scripted swipes. The files here hold sizes and times, never titles or text.

The phone: G301, Android 11, 720 by 1560 at 60 Hz, PowerVR GE8320.

## M1: EPUB, 2026-12-02

`m1.json` is the largest of the owner's EPUBs (3.0 MB) and one of middling size (0.4 MB), each opened four times and scrolled with one pattern per opening. `m1-long.json` is a made-up book with paragraphs of 1,500 to 12,000 characters.

| Measure | Result |
|---|---|
| Cold start, ten books in the library | 539 to 558 ms as Android counts it; Leaf's first frame 190 to 200 ms after its own start |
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
