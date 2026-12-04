import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/app/paths.dart';
import 'package:leaf/library/cover_colour.dart';
import 'package:leaf/library/library.dart';

import '../support/epub_fixture.dart';

/// A picture of a cover: a ground of one colour with, perhaps, a block of
/// another on it that takes up [share] of its height.
Future<List<int>> cover(Color ground, {Color? block, double share = 0}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 120, 180), ui.Paint()..color = ground);
  if (block != null) canvas.drawRect(Rect.fromLTWH(0, 0, 120, 180 * share), ui.Paint()..color = block);
  final image = await recorder.endRecording().toImage(120, 180);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('leaf-colour-'));
  tearDown(() => folder.deleteSync(recursive: true));

  Future<Color> found(List<int> picture) async {
    final file = File('${folder.path}/cover.png')..writeAsBytesSync(picture);
    return Color(await colourOfCover(file));
  }

  test('a cover of one colour gives that colour', () async {
    final colour = HSLColor.fromColor(await found(await cover(const Color(0xFF8A1F2B))));
    expect(colour.hue, closeTo(HSLColor.fromColor(const Color(0xFF8A1F2B)).hue, 4));
  });

  test('the vivid part of a cover counts for more than the pale part around it', () async {
    final colour = await found(await cover(const Color(0xFFF4F0E4), block: const Color(0xFF1F3F9A), share: 0.25));
    final hue = HSLColor.fromColor(colour).hue;
    expect(hue, inInclusiveRange(205, 245), reason: 'blue, though three quarters of the cover are cream');
  });

  test('of two colours the one there is more of wins, and they are not mixed', () async {
    final colour = await found(await cover(const Color(0xFFD9A400), block: const Color(0xFFC0202A), share: 0.3));
    final hue = HSLColor.fromColor(colour).hue;
    expect(hue, inInclusiveRange(35, 60), reason: 'the yellow, not an orange between the two');
  });

  test('a cover in black, white and grey has no colour to give, nor has a file that is no picture', () async {
    expect(
      await found(await cover(const Color(0xFFEDEDED), block: const Color(0xFF202020), share: 0.4)),
      const Color(0x00000000),
    );
    final file = File('${folder.path}/not.png')..writeAsStringSync('not a picture');
    expect(await colourOfCover(file), 0);
    expect(await colourOfCover(File('${folder.path}/none.png')), 0);
  });

  test('the ground under a book is its colour made pale on the light page and deep on the dark one', () {
    const wine = 0xFF8A1F2B;
    const paper = [Color(0xFFEFDCDA), Color(0xFFE8C4C9)];
    List<HSLColor> shades({required bool dark}) => [
      for (final shade in groundsOf(wine, dark: dark, otherwise: paper)) HSLColor.fromColor(shade),
    ];
    final light = shades(dark: false);
    final dark = shades(dark: true);
    // Two shades each, the lighter first, for the ground to run from one into the other.
    expect(light.first.lightness, closeTo(0.905, 0.01));
    expect(light.last.lightness, closeTo(0.825, 0.01));
    expect(dark.first.lightness, closeTo(0.235, 0.01));
    expect(dark.last.lightness, closeTo(0.145, 0.01));
    // Neighbours on the wheel of colours, and neither of them loud.
    final apart = (light.first.hue - light.last.hue).abs();
    expect(apart > 180 ? 360 - apart : apart, closeTo(18, 3));
    expect(light.last.saturation, lessThan(0.5));
    // A shade nearer the page for the bar over the book's pages.
    expect(
      HSLColor.fromColor(barOf(wine, dark: false, otherwise: paper.first)).lightness,
      greaterThan(light.last.lightness),
    );
    // Without a colour, the plain tones.
    expect(groundsOf(0, dark: false, otherwise: paper), paper);
    expect(groundsOf(null, dark: true, otherwise: paper), paper);
  });

  test('the library finds the colour of a cover once it is made, and keeps it', () async {
    final paths = AppPaths(folder)..create();
    final picture = await cover(const Color(0xFF1F3F9A));
    final library = Library(
      paths,
      makeCover: (paths, meta) async {
        paths.coverFile(meta.hash).writeAsBytesSync(picture);
        return true;
      },
    );
    final meta = await library.add(
      buildEpub(title: 'Walden', chapters: {'a.xhtml': xhtml('<p>Text.</p>')}),
      name: 'Walden.epub',
    );
    expect(library.colourOf(meta.hash), isNull);
    for (var wait = 0; wait < 100 && library.colourOf(meta.hash) == null; wait++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final hue = HSLColor.fromColor(Color(library.colourOf(meta.hash)!)).hue;
    expect(hue, inInclusiveRange(205, 245));
    // Known at once the next time the app starts, without looking at the cover.
    expect(Library(paths, makeCover: (paths, meta) async => false).colourOf(meta.hash), library.colourOf(meta.hash));
    // And forgotten with the book.
    library.remove(meta.hash);
    expect(library.colourOf(meta.hash), isNull);
  });
}
