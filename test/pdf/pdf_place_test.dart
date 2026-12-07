import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:alice/book/model.dart';
import 'package:alice/pdf/pdf_place.dart';

void main() {
  // Three pages of different heights, one under the other.
  const pages = [Rect.fromLTWH(0, 0, 600, 800), Rect.fromLTWH(0, 800, 600, 400), Rect.fromLTWH(0, 1200, 600, 800)];

  test('a line down the pages is a page and a part of it', () {
    expect(placeAt(pages, 0), Position.start);
    expect(placeAt(pages, 400), const Position(0, 0, 5000));
    expect(placeAt(pages, 800), const Position(1));
    expect(placeAt(pages, 900), const Position(1, 0, 2500));
    expect(placeAt(pages, 1999), const Position(2, 0, 9988));
    // Lines above the first page and below the last stay inside the book.
    expect(placeAt(pages, -50), Position.start);
    expect(placeAt(pages, 5000), const Position(2, 0, 9999));
    expect(placeAt(const [], 10), Position.start);
  });

  test('a place goes back to the line it came from', () {
    for (final top in [0.0, 1.0, 399.5, 800.0, 1100.0, 1750.25]) {
      expect(topOf(pages, placeAt(pages, top)), closeTo(top, 0.1), reason: 'top $top');
    }
    // A place from a longer book than this one lands on the last page.
    expect(topOf(pages, const Position(9)), 1200);
  });

  test('the same place holds when the pages are drawn at another size', () {
    final larger = [for (final page in pages) Rect.fromLTWH(0, page.top * 1.8, 1080, page.height * 1.8)];
    final place = placeAt(pages, 900);
    expect(topOf(larger, place), closeTo(900 * 1.8, 0.2));
  });

  test('progress counts pages and parts of them', () {
    expect(progressOf(Position.start, 3), 0);
    expect(progressOf(const Position(1, 0, 5000), 3), closeTo(0.5, 0.0001));
    expect(progressOf(const Position(2, 0, 9999), 3), closeTo(1, 0.001));
    expect(progressOf(Position.start, 0), 0);
  });

  test('a hair of a difference is not another place', () {
    expect(placesDiffer(const Position(4, 0, 1000), const Position(4, 0, 1020)), isFalse);
    expect(placesDiffer(const Position(4, 0, 1000), const Position(4, 0, 1100)), isTrue);
    expect(placesDiffer(const Position(4, 0, 1000), const Position(5, 0, 1000)), isTrue);
  });
}
