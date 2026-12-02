import 'dart:ui' show Rect;

import '../book/model.dart';

/// A place in a PDF is written as a [Position]: its chapter is the page,
/// counted from zero, and its offset is how far down that page, in ten
/// thousandths of the page's height. That way it means the same on a phone
/// and on a wide window.
const pageParts = 10000;

/// The place whose line is [top] down the pages laid out as [pages].
Position placeAt(List<Rect> pages, double top) {
  if (pages.isEmpty) return Position.start;
  // The first page that reaches below the line.
  var low = 0;
  var high = pages.length - 1;
  while (low < high) {
    final middle = (low + high) ~/ 2;
    if (pages[middle].bottom > top) {
      high = middle;
    } else {
      low = middle + 1;
    }
  }
  final page = pages[low];
  final down = page.height <= 0 ? 0.0 : ((top - page.top) / page.height).clamp(0.0, 1.0);
  return Position(low, 0, (down * pageParts).round().clamp(0, pageParts - 1));
}

/// How far down the pages laid out as [pages] the line of [position] is.
double topOf(List<Rect> pages, Position position) {
  if (pages.isEmpty) return 0;
  final page = pages[position.chapter.clamp(0, pages.length - 1)];
  return page.top + page.height * position.offset.clamp(0, pageParts) / pageParts;
}

/// How far through a PDF of [pageCount] pages [position] is, from 0 to 1.
double progressOf(Position position, int pageCount) {
  if (pageCount <= 0) return 0;
  return ((position.chapter + position.offset / pageParts) / pageCount).clamp(0.0, 1.0);
}

/// Whether two places are far enough apart to be different places: more than
/// a few pixels on any screen.
bool placesDiffer(Position a, Position b) => a.chapter != b.chapter || (a.offset - b.offset).abs() > 30;
