# Scroll probe results

Measured on 2026-12-02 on the owner's phone: General Mobile G301 (MediaTek
MT6765, PowerVR GE8320, 64-bit Android 11, 720×1560 at 60 Hz), with Flutter
3.50.1 and pdfrx 3.2.0, release builds.

## Outcome

Flutter's default renderer (Impeller on OpenGL ES) scrolls real books smoothly
on this phone, so Leaf is built with Flutter and needs no renderer switch.
While content was moving, at least 95 of 100 screen refreshes got a new frame
in every case, and the wait between two frames was never longer than two
refreshes (33 ms). The plan's other limit, no frame over 50 ms, was met while
scrolling but missed once by a frame of 61 ms described below.

## Second run: default renderer, PDF viewer tuned

After the first run the PDF viewer was given the same fling as the EPUB list
(`ClampingScrollPhysics`). "Smooth" is the share of screen refreshes that got a
new frame while the content was moving.

| Book | Pattern | Smooth | Missed / moving frames | Longest wait | Travelled | Sideways |
|---|---|---|---|---|---|---|
| EPUB, 1984 in Turkish (582,000 characters) | slow drags | 99.4% | 3 / 515 | 32.7 ms | 2217 px | 0 px |
| EPUB, 1984 in Turkish (582,000 characters) | flicks forward | 100% | 0 / 453 | 17.7 ms | 8144 px | 0 px |
| EPUB, 1984 in Turkish (582,000 characters) | flicks back | 100% | 0 / 224 | 17.7 ms | 3959 px | 0 px |
| EPUB, 1984 in Turkish (582,000 characters) | diagonal and sideways drags | 100% | 0 / 77 | 17.7 ms | 496 px | 0 px |
| EPUB, Deccal (paragraphs up to 7,454 characters) | slow drags | 99.8% | 1 / 508 | 30.7 ms | 2197 px | 0 px |
| EPUB, Deccal (paragraphs up to 7,454 characters) | flicks forward | 100% | 0 / 452 | 24.9 ms | 8108 px | 0 px |
| EPUB, Deccal (paragraphs up to 7,454 characters) | flicks back | 100% | 0 / 226 | 18.9 ms | 4049 px | 0 px |
| EPUB, Deccal (paragraphs up to 7,454 characters) | diagonal and sideways drags | 100% | 0 / 76 | 17.7 ms | 497 px | 0 px |
| PDF scan, Sartre (786 pages, JBIG2) | slow drags | 99.5% | 3 / 544 | 32.7 ms | 2267 px | 0 px |
| PDF scan, Sartre (786 pages, JBIG2) | flicks forward | 98.5% | 7 / 446 | 32.8 ms | 8089 px | 0 px |
| PDF scan, Sartre (786 pages, JBIG2) | flicks back | 100% | 0 / 225 | 17.9 ms | 4051 px | 0 px |
| PDF scan, Sartre (786 pages, JBIG2) | diagonal and sideways drags | 98.7% | 1 / 75 | 31 ms | 496 px | 0 px |
| PDF scan, Popol Vuh (388 pages, JPEG 2000) | slow drags | 98.7% | 7 / 537 | 32.8 ms | 2255 px | 0 px |
| PDF scan, Popol Vuh (388 pages, JPEG 2000) | flicks forward | 99.7% | 1 / 385 | 31 ms | 7338 px | 0 px |
| PDF scan, Popol Vuh (388 pages, JPEG 2000) | flicks back | 99.5% | 1 / 221 | 32.6 ms | 4025 px | 0 px |
| PDF scan, Popol Vuh (388 pages, JPEG 2000) | diagonal and sideways drags | 100% | 0 / 76 | 18.1 ms | 490 px | 0 px |
| PDF text, Addiction by Design (457 pages) | slow drags | 99.6% | 2 / 545 | 33.3 ms | 2267 px | 0 px |
| PDF text, Addiction by Design (457 pages) | flicks forward | 95.1% | 22 / 429 | 33.2 ms | 8097 px | 0 px |
| PDF text, Addiction by Design (457 pages) | flicks back | 99.6% | 1 / 226 | 32.4 ms | 4043 px | 0 px |
| PDF text, Addiction by Design (457 pages) | diagonal and sideways drags | 100% | 0 / 76 | 17.7 ms | 496 px | 0 px |

Frame cost in the same run, in milliseconds (a refresh lasts 16.7 ms):

| Book | Pattern | Build p50 / p99 / max | Raster p50 / p99 / max |
|---|---|---|---|
| EPUB, 1984 in Turkish (582,000 characters) | slow drags | 0.7 / 2.6 / 7.8 | 6.1 / 16.3 / 20.4 |
| EPUB, 1984 in Turkish (582,000 characters) | flicks forward | 1.1 / 6.4 / 8.9 | 7 / 16.3 / 16.5 |
| EPUB, 1984 in Turkish (582,000 characters) | flicks back | 1.3 / 3.2 / 3.5 | 8.2 / 9.2 / 10.5 |
| EPUB, 1984 in Turkish (582,000 characters) | diagonal and sideways drags | 1 / 2.8 / 16.7 | 8.2 / 12 / 49.8 |
| EPUB, Deccal (paragraphs up to 7,454 characters) | slow drags | 0.6 / 1.9 / 7.1 | 6.1 / 8.6 / 10.3 |
| EPUB, Deccal (paragraphs up to 7,454 characters) | flicks forward | 1.2 / 6 / 13 | 7 / 9.8 / 10.9 |
| EPUB, Deccal (paragraphs up to 7,454 characters) | flicks back | 1.3 / 3.1 / 5 | 7.9 / 8.7 / 9.3 |
| EPUB, Deccal (paragraphs up to 7,454 characters) | diagonal and sideways drags | 0.9 / 3 / 20.3 | 8 / 11.1 / 34.6 |
| PDF scan, Sartre (786 pages, JBIG2) | slow drags | 1.6 / 2.5 / 3.7 | 3.6 / 4.7 / 5.2 |
| PDF scan, Sartre (786 pages, JBIG2) | flicks forward | 2.4 / 3.7 / 12.9 | 4.8 / 16.5 / 17.6 |
| PDF scan, Sartre (786 pages, JBIG2) | flicks back | 2.8 / 3.4 / 5.5 | 5 / 5.5 / 6 |
| PDF scan, Sartre (786 pages, JBIG2) | diagonal and sideways drags | 2.3 / 3 / 3.2 | 4.7 / 5.4 / 6.2 |
| PDF scan, Popol Vuh (388 pages, JPEG 2000) | slow drags | 1.7 / 4.6 / 5.6 | 3.9 / 7 / 22.4 |
| PDF scan, Popol Vuh (388 pages, JPEG 2000) | flicks forward | 2.4 / 5.4 / 10.9 | 4.5 / 7.8 / 16.4 |
| PDF scan, Popol Vuh (388 pages, JPEG 2000) | flicks back | 2.5 / 4.7 / 6.9 | 4.5 / 7.6 / 9 |
| PDF scan, Popol Vuh (388 pages, JPEG 2000) | diagonal and sideways drags | 1.9 / 3.1 / 6.1 | 4.5 / 7 / 7.2 |
| PDF text, Addiction by Design (457 pages) | slow drags | 1.6 / 2.5 / 3.4 | 3.8 / 5.1 / 6.8 |
| PDF text, Addiction by Design (457 pages) | flicks forward | 2.6 / 3.6 / 4.3 | 5.1 / 7.5 / 9.6 |
| PDF text, Addiction by Design (457 pages) | flicks back | 2.7 / 3.5 / 4 | 5 / 7.1 / 7.8 |
| PDF text, Addiction by Design (457 pages) | diagonal and sideways drags | 2.3 / 3 / 3.2 | 4.9 / 6 / 6.3 |

One thing is unexplained. In both EPUBs the purely sideways drag, during which
nothing moves, was followed by a short burst of about nine frames. The first
two of them were slow: 61 ms in total for one book (16.7 ms build, then 49.8 ms
raster) and 50 ms for the other. It did not happen in the PDFs, and never while
scrolling. It is to be traced in M1.

## PDFium on its own

Time for PDFium to open a file with all its pages, and to draw one page at the
screen's width (720 px) and at a quarter of it, on pages not drawn before.

| Book | Open | Page at quarter width | Page at full width |
|---|---|---|---|
| PDF scan, Sartre (786 pages, JBIG2) | 3666 ms | 37–167 ms | 216–269 ms |
| PDF scan, Popol Vuh (388 pages, JPEG 2000) | 2369 ms | 136–251 ms | 836–849 ms |
| PDF text, Addiction by Design (457 pages) | 3812 ms | 6–10 ms | 20–28 ms |

The Popol Vuh scan stores every page as JPEG 2000 images of 2007×3212 pixels,
which is why its pages take close to a second each.

## Drawing PDF pages (third run)

The owner found the Popol Vuh scan slow to load. pdfrx draws every page at
200 dpi before showing it, which for this book is 1417 pixels wide on a screen
that shows 720. The probe now asks for the sharpness the screen shows at
fit-to-width. "First screen sharp" is the time from creating the viewer until
every page on screen has its final image. The other columns are the longest
single stretch during which some page on screen did not.

| Popol Vuh, pages drawn | First screen sharp | Slow drags | Flicks forward | Flicks back |
|---|---|---|---|---|
| at 200 dpi (pdfrx's default) | 5.8 s | 11.5 s | 20.8 s | 13.6 s |
| at the screen's sharpness | 2.2 s | 19 ms | 7.0 s | 17 ms |
| rough first (a third of that), then sharp | 4.3 s | 17.8 s | 21.0 s | 13.3 s |

At the screen's sharpness, pages are ready before they are reached at reading
speed and when going back. Fast flicks through pages not yet drawn still
outrun PDFium, which needs about 0.85 seconds for each page of this book.
Rough-first reaches a sharp first screen sooner than the default, but once the
view moves it is no better, and on slow drags it is worse. The likely reason,
not confirmed, is that the sharp pass covers only what is on screen, so it is
started again as the view moves and each attempt decodes the page's JPEG 2000
images from scratch.

The other two PDFs at the screen's sharpness:

| Book | First screen sharp | Slow drags | Flicks forward | Flicks back |
|---|---|---|---|---|
| PDF scan, Sartre | 834 ms | 23 ms | 20 ms | 19 ms |
| PDF text, Addiction by Design | 552 ms | 21 ms | 23 ms | 18 ms |

Scrolling stayed smooth in all five cases: 97 to 100 of 100 refreshes got a
frame while content moved.

### Converting the book instead

Tried on the desktop with Ghostscript 10.08: re-encoding the large JPEG 2000
images as JPEG keeps the text layer and looks the same, but the file grows
from 17 MB to 157 MB, the small JPEG 2000 backgrounds stay, and poppler draws a
page only about twice as fast (377 ms to 190 ms). Not worth it.

Of the owner's ten PDFs only this one stores every page as JPEG 2000. One
other (Kısa Dünya Tarihi) has a few such images.

## Desktop window

Measured on 2026-12-02 on the owner's desktop: Arch Linux, KDE Plasma 6.8.3 on
Wayland, AMD integrated graphics, two 1920×1080 monitors at 100% scale (HDMI at
75 Hz, the laptop panel at 60 Hz). `tool/desktop_check.py` opens the Linux
build with the EPUB on screen and drives the window with KWin scripts: 24
resizes each confirmed by the app, 240 more in a row, and 4 moves to the other
monitor and back with a resize on each.

| Run | Steps | Slowest confirmed resize | Frames per second, monitor 1 | Monitor 2 | Worst raster while scrolling | Worst raster in the whole run |
|---|---|---|---|---|---|---|
| Wayland, text still | all passed | 97 ms | – | – | – / – ms | 32.4 ms |
| Wayland, text scrolling | all passed | 89 ms | 60 | 60 | 2.6 / 3.6 ms | 54.2 ms |
| XWayland, text scrolling | all passed | 103 ms | 60 | 57.1 | 7.3 / 24.3 ms | 24.3 ms |

- Leaf runs as a native Wayland window. XWayland also passed and stays the
  fallback.
- Screenshots after the resizes and on the second monitor showed the text
  filling the window, laid out again for the new width, with Turkish letters
  drawn correctly.
- Flutter draws 60 frames a second on both monitors, so the 75 Hz monitor is
  not used to the full.
- A frame drawn during a resize costs up to about 50 ms, so the text lags a
  little behind the window edge while it is dragged.
- The three test PDFs opened on the desktop with their first screen sharp in
  0.3 s (text), 0.3 s (Sartre scan) and 0.6 s (Popol Vuh scan).
- Not tested: a change of display scale, and monitors at different scales.
  Flutter 3.50 has open reports for those (flutter/flutter #196476), and both
  monitors here run at 100%.
- GTK prints "Unable to load from the cursor theme" once at start on Wayland.
  Whether the mouse pointer changes shape over text is to be checked in M1.

## First run: both renderers

An earlier version of the probe, with pdfrx's default fling, and with every
frame counted, including the repaints that follow when a PDF page finishes
drawing. "On time" is therefore lower for PDFs than "smooth" above.

| Book | Renderer | On time | Raster p50 (slow drags) | Worst frame |
|---|---|---|---|---|
| EPUB, 1984 in Turkish (582,000 characters) | Impeller (OpenGL ES) | 99.8% | 6 ms | 23.7 ms |
| EPUB, 1984 in Turkish (582,000 characters) | Skia | 99.9% | 4.5 ms | 17.5 ms |
| EPUB, 1984 in Turkish, text not selectable | Impeller (OpenGL ES) | 99.9% | 6.2 ms | 23 ms |
| EPUB, 1984 in Turkish, text not selectable | Skia | 99.9% | 4.6 ms | 19.4 ms |
| EPUB, Deccal (paragraphs up to 7,454 characters) | Impeller (OpenGL ES) | 100% | 6.1 ms | 19.7 ms |
| EPUB, Deccal (paragraphs up to 7,454 characters) | Skia | 99.9% | 4.5 ms | 18 ms |
| PDF scan, Sartre (786 pages, JBIG2) | Impeller (OpenGL ES) | 98.4% | 3.8 ms | 34.8 ms |
| PDF scan, Sartre (786 pages, JBIG2) | Skia | 99.2% | 4.1 ms | 30.4 ms |
| PDF scan, Popol Vuh (388 pages, JPEG 2000) | Impeller (OpenGL ES) | 94.9% | 3.9 ms | 26.2 ms |
| PDF scan, Popol Vuh (388 pages, JPEG 2000) | Skia | 92.9% | 4.6 ms | 44.1 ms |
| PDF text, Addiction by Design (457 pages) | Impeller (OpenGL ES) | 98% | 3.7 ms | 33.1 ms |
| PDF text, Addiction by Design (457 pages) | Skia | 99% | 4 ms | 38.9 ms |

Skia draws a frame about a quarter faster, but both keep up with the screen.
Skia is switched on with a setting Flutter has deprecated, so it is not used.
Making the text selectable made no measurable difference.

## Translation from the phone

Five sentences sent one at a time to Google's keyless endpoint with Dart's own
HTTP client: all five answered, in 288, 497, 836, 545 and 535 ms. The first
includes setting up the connection.
