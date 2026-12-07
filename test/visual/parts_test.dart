// Pictures of the reader's smaller parts, drawn with a made-up book: the note
// card, the way back after a jump, the contents on a wide window. Saved to the
// folder named by ALICE_SHOTS, and skipped without it.
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/settings.dart';
import 'package:material_ui/material_ui.dart';

import '../support/book_fixture.dart';
import '../support/screens.dart';

/// Where on screen the link with the given text is.
Offset linkAt(WidgetTester tester, String text) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
    var start = 0;
    Offset? found;
    paragraph.text.visitChildren((span) {
      if (span is TextSpan && span.text != null) {
        if (span.text == text && span.recognizer is TapGestureRecognizer) {
          final box = paragraph.getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + 1)).first;
          found = paragraph.localToGlobal(box.toRect().center);
          return false;
        }
        start += span.text!.length;
      }
      return true;
    });
    if (found != null) return found!;
  }
  throw StateError('no link "$text" on screen');
}

void main() {
  final shots = Platform.environment['ALICE_SHOTS'];
  final skip = shots == null ? 'set ALICE_SHOTS to a folder to run this' : null;

  setUpAll(loadAppFonts);

  Future<TestApp> open(WidgetTester tester, ({Size size, double pixelRatio}) screen, {bool dark = false}) async {
    useScreen(tester, screen);
    final app = TestApp.create();
    addTearDown(app.dispose);
    if (dark) app.settings.theme = ThemeChoice.dark;
    final meta = (await tester.runAsync(() => app.library.add(readingBook(), name: 'book.epub')))!;
    await tester.pumpWidget(app.widget);
    await app.shoot(tester, '$shots/parts-list-${screen == phone ? 'phone' : 'desktop'}${dark ? '-dark' : ''}.png');
    await tester.tap(find.byKey(ValueKey(meta.hash)));
    await app.settle(tester);
    await app.settle(tester);
    return app;
  }

  for (final dark in [false, true]) {
    final tone = dark ? '-dark' : '';

    testWidgets('phone: note card and the way back$tone', skip: skip != null, (tester) async {
      final app = await open(tester, phone, dark: dark);
      await tester.tapAt(linkAt(tester, '¹'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await app.shoot(tester, '$shots/parts-note-phone$tone.png');
      await tester.tapAt(const Offset(180, 100));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tapAt(linkAt(tester, 'Onwards'));
      await app.settle(tester);
      await app.shoot(tester, '$shots/parts-back-phone$tone.png');
    });

    testWidgets('desktop: contents and note card$tone', skip: skip != null, (tester) async {
      final app = await open(tester, desktop, dark: dark);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(640, 400));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(const Offset(640, 4));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('Contents'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await app.shoot(tester, '$shots/parts-contents-desktop$tone.png');
      await tester.tapAt(const Offset(900, 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tapAt(linkAt(tester, '¹'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await app.shoot(tester, '$shots/parts-note-desktop$tone.png');
    });

    testWidgets('phone: the translation of a word, low and high on the screen$tone', skip: skip != null, (
      tester,
    ) async {
      final app = await open(tester, phone, dark: dark);
      app.translator
        ..says = ((text) => 'paragraf')
        ..meanings = [
          (kind: 'isim', words: ['fıkra', 'bent', 'madde', 'satırbaşı']),
          (kind: 'fiil', words: ['paragraflara ayırmak']),
        ];
      Offset word(int number) {
        final box = tester.getRect(find.textContaining(paragraph(1, number), findRichText: true).first);
        return Offset(box.left + box.width * 0.5, box.top + 14);
      }

      await tester.longPressAt(word(2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await app.shoot(tester, '$shots/parts-translation-phone$tone.png');

      await tester.tapAt(word(1));
      await tester.pump(const Duration(milliseconds: 400));
      app.translator
        ..says = ((text) => 'Ekranın yalnızca bir kısmını tutması için birkaç satır boyunca devam eder.')
        ..meanings = const [];
      await tester.longPressAt(word(5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await app.shoot(tester, '$shots/parts-translation-phone-top$tone.png');
    });

    testWidgets('desktop: the translation of a sentence and of a word$tone', skip: skip != null, (tester) async {
      final app = await open(tester, desktop, dark: dark);
      app.translator.says = (text) => 'Ekranın yalnızca bir kısmını tutması için birkaç satır boyunca devam eder.';
      final box = tester.getRect(find.textContaining(paragraph(1, 4), findRichText: true).first);
      final from = Offset(box.left + 40, box.top + 14);
      final to = Offset(box.left + 420, box.top + 14);
      final mouse = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await mouse.moveTo(to);
      await tester.pump();
      await mouse.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await app.shoot(tester, '$shots/parts-translation-desktop$tone.png');
      await mouse.removePointer();
    });
  }
}
