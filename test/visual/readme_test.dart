// The pictures in README.md, of the app with a library of books that are in
// the public domain, their covers drawn here. Skipped unless ALICE_README_SHOTS
// names the folder they go to:
//
//   ALICE_README_SHOTS=docs/screenshots flutter test test/visual/readme_test.dart
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/settings.dart';
import 'package:alice/book/model.dart';
import 'package:alice/library/library.dart';
import 'package:material_ui/material_ui.dart';

import '../support/epub_fixture.dart';
import '../support/screens.dart';

/// The opening of the first chapter of Alice's Adventures in Wonderland
/// (Lewis Carroll, 1865).
const _rabbitHole = [
  'Alice was beginning to get very tired of sitting by her sister on the bank, and of having nothing to do: '
      'once or twice she had peeped into the book her sister was reading, but it had no pictures or '
      'conversations in it, “and what is the use of a book,” thought Alice “without pictures or conversations?”',
  'So she was considering in her own mind (as well as she could, for the hot day made her feel very sleepy '
      'and stupid), whether the pleasure of making a daisy-chain would be worth the trouble of getting up and '
      'picking the daisies, when suddenly a White Rabbit with pink eyes ran close by her.',
  'There was nothing so very remarkable in that; nor did Alice think it so very much out of the way to hear '
      'the Rabbit say to itself, “Oh dear! Oh dear! I shall be late!” (when she thought it over afterwards, it '
      'occurred to her that she ought to have wondered at this, but at the time it all seemed quite natural); '
      'but when the Rabbit actually took a watch out of its waistcoat-pocket, and looked at it, and then hurried '
      'on, Alice started to her feet, for it flashed across her mind that she had never before seen a rabbit '
      'with either a waistcoat-pocket, or a watch to take out of it, and burning with curiosity, she ran across '
      'the field after it, and fortunately was just in time to see it pop down a large rabbit-hole under the hedge.',
  'In another moment down went Alice after it, never once considering how in the world she was to get out again.',
  'The rabbit-hole went straight on like a tunnel for some way, and then dipped suddenly down, so suddenly '
      'that Alice had not a moment to think about stopping herself before she found herself falling down a '
      'very deep well.',
];

/// The library: title, writer, the colours of the cover (none: a book without
/// a picture of its cover), and how far it has been read, if at all. The
/// first is the one being read.
const _books = <(String, String, Color?, Color?, double?)>[
  ('Alice’s Adventures in Wonderland', 'Lewis Carroll', Color(0xFF2C4770), Color(0xFFF3E6C8), 0.34),
  ('Pride and Prejudice', 'Jane Austen', Color(0xFF7A2E3A), Color(0xFFF6E7DA), 0.62),
  ('Moby-Dick', 'Herman Melville', Color(0xFF1F4E5F), Color(0xFFE8EEE9), 0.08),
  ('The Odyssey', 'Homer', Color(0xFFA0522D), Color(0xFFFBEBD6), 0.91),
  ('Middlemarch', 'George Eliot', Color(0xFFC9A03A), Color(0xFF2B2320), null),
  ('Walden', 'Henry David Thoreau', null, null, 0.27),
  ('Frankenstein', 'Mary Shelley', Color(0xFF3B3A5A), Color(0xFFE9E4F2), null),
  ('Meditations', 'Marcus Aurelius', Color(0xFF8C8577), Color(0xFFFAF6EE), 0.45),
  ('Dracula', 'Bram Stoker', Color(0xFF1E1A1C), Color(0xFFD7263D), null),
  ('Jane Eyre', 'Charlotte Brontë', Color(0xFF5B3A29), Color(0xFFF2E3CF), null),
  ('Great Expectations', 'Charles Dickens', null, null, null),
  ('The Picture of Dorian Gray', 'Oscar Wilde', Color(0xFF6D5A8C), Color(0xFFF4EEF8), null),
];

/// A cover in the manner of a plain cloth binding: a frame, the title, a short
/// rule and the writer.
Future<Uint8List> _cover(String title, String writer, Color ground, Color ink) async {
  const width = 600.0, height = 900.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, width, height), Paint()..color = ground);
  canvas.drawRect(
    const Rect.fromLTWH(34, 34, width - 68, height - 68),
    Paint()
      ..color = ink.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3,
  );
  ui.Paragraph words(String text, double size, int weight, {bool italic = false}) {
    final builder = ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: TextAlign.center, maxLines: 5))
      ..pushStyle(
        ui.TextStyle(
          color: ink,
          fontFamily: 'Literata',
          fontSize: size,
          height: 1.12,
          fontStyle: italic ? FontStyle.italic : FontStyle.normal,
          fontWeight: weight >= 600 ? FontWeight.w700 : FontWeight.w400,
          fontVariations: [ui.FontVariation('wght', weight.toDouble())],
        ),
      )
      ..addText(text);
    return builder.build()..layout(const ui.ParagraphConstraints(width: width - 150));
  }

  // As large as it can be without a word broken across two lines: each word
  // is measured on its own, unbroken.
  var size = 70.0;
  bool fits(double size) => title.split(' ').every((word) => words(word, size, 600).maxIntrinsicWidth <= width - 150);
  while (!fits(size) && size > 30) {
    size -= 4;
  }
  final name = words(title, size, 600);
  final top = 300 - name.height / 2;
  canvas.drawParagraph(name, Offset(75, top));
  canvas.drawRect(
    Rect.fromLTWH(width / 2 - 30, top + name.height + 46, 60, 3),
    Paint()..color = ink.withValues(alpha: 0.7),
  );
  canvas.drawParagraph(words(writer, 34, 400, italic: true), Offset(75, top + name.height + 82));
  final image = await recorder.endRecording().toImage(width.toInt(), height.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

void main() {
  final shots = Platform.environment['ALICE_README_SHOTS'];

  setUpAll(loadAppFonts);

  /// Starts the app with the library above. Returns the book being read.
  Future<(TestApp, BookMeta)> start(
    WidgetTester tester,
    ({Size size, double pixelRatio}) screen, {
    bool dark = false,
  }) async {
    useScreen(tester, screen);
    final app = TestApp.create(connected: true);
    addTearDown(app.dispose);
    if (dark) app.settings.theme = ThemeChoice.dark;
    app.translator
      ..says = ((text) => text.trim().toLowerCase() == 'tired' ? 'yorgun' : text)
      ..meanings = [
        (kind: 'sıfat', words: ['yorgun', 'bitkin', 'bıkkın', 'usanmış']),
      ];
    late BookMeta reading;
    await tester.runAsync(() async {
      final read = <(BookMeta, double)>[];
      // Added from the last to the first, so that the first is the newest.
      for (final (title, writer, ground, ink, progress) in _books.reversed) {
        final first = title.startsWith('Alice');
        final chapters = {
          'one.xhtml': xhtml(
            first
                ? '<h2>Chapter I. Down the Rabbit-Hole</h2>${_rabbitHole.map((text) => '<p>$text</p>').join()}'
                : '<p>$title, by $writer.</p>',
          ),
          'two.xhtml': xhtml('<p>The second chapter.</p>'),
        };
        final picture = ground == null ? null : await _cover(title, writer, ground, ink!);
        final meta = await app.library.add(
          buildEpub(
            title: title,
            author: writer,
            chapters: chapters,
            extra: {'cover.png': ?picture},
            metadata: picture == null ? '' : '<meta name="cover" content="x${chapters.length}"/>',
          ),
          name: '$title.epub',
        );
        if (first) reading = meta;
        if (progress != null) read.add((meta, progress));
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      // Read from the end of the list to its start, so that the first was read last of all.
      for (final (meta, progress) in read) {
        app.library.saveState(meta.hash, Position.start, progress);
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      for (var wait = 0; wait < 80; wait++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final covers = app.library.books.where((book) => app.library.coverOf(book.hash).existsSync()).length;
        if (covers >= _books.where((book) => book.$3 != null).length && app.library.colourOf(reading.hash) != null) {
          break;
        }
      }
    });
    await tester.pumpWidget(app.widget);
    await app.settle(tester, const Duration(milliseconds: 400));
    await app.settle(tester);
    return (app, reading);
  }

  if (shots == null) {
    test('the pictures in README.md', skip: 'set ALICE_README_SHOTS to the folder they go to', () {});
    return;
  }

  testWidgets('the library on the desktop', (tester) async {
    debugDisableShadows = false;
    final (app, _) = await start(tester, (size: desktop.size, pixelRatio: 1.5));
    await app.shoot(tester, '$shots/desktop-library.png');
    debugDisableShadows = true;
  });

  for (final dark in [false, true]) {
    testWidgets('the library on the phone${dark ? ', dark' : ''}', (tester) async {
      debugDisableShadows = false;
      final (app, _) = await start(tester, phone, dark: dark);
      await app.shoot(tester, '$shots/phone-library${dark ? '-dark' : ''}.png');
      debugDisableShadows = true;
    });
  }

  testWidgets('a word translated on the phone', (tester) async {
    debugDisableShadows = false;
    final (app, reading) = await start(tester, phone);
    await tester.tap(find.byKey(ValueKey(reading.hash)));
    await app.settle(tester, const Duration(milliseconds: 600));
    await app.settle(tester);
    // Where the word is, read off the paragraph it is in.
    final paragraph = tester.renderObject<RenderParagraph>(
      find.textContaining('Alice was beginning', findRichText: true).first,
    );
    final at = paragraph.text.toPlainText().indexOf('tired');
    final box = paragraph.getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + 5)).first.toRect();
    final word = paragraph.localToGlobal(box.center);
    // Marked with the mouse, which brings no menu of the phone's own with it.
    await tester.tapAt(word, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(word, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(app.translator.asked.last.trim(), 'tired');
    await app.shoot(tester, '$shots/phone-translation.png');
    debugDisableShadows = true;
  });

  testWidgets('the settings on the phone', (tester) async {
    final (app, _) = await start(tester, phone);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Sync now'));
    await app.until(tester, () => app.syncer.lastSynced != null && !app.syncer.running);
    await tester.pump(const Duration(seconds: 2));
    await app.until(tester, () => !app.syncer.running);
    await app.shoot(tester, '$shots/phone-settings.png');
  });
}
