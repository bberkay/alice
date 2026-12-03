import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/library/library.dart';
import 'package:leaf/translate/translator.dart';
import 'package:material_ui/material_ui.dart';

import '../support/book_fixture.dart';
import '../support/screens.dart';

void main() {
  setUpAll(loadAppFonts);

  late TestApp app;
  late BookMeta meta;

  Future<void> openBook(WidgetTester tester, {({Size size, double pixelRatio}) screen = phone}) async {
    useScreen(tester, screen);
    app = TestApp.create();
    addTearDown(app.dispose);
    meta = (await tester.runAsync(() => app.library.add(readingBook(), name: 'book.epub')))!;
    await tester.pumpWidget(app.widget);
    await tester.tap(find.byKey(ValueKey(meta.hash)));
    await app.settle(tester);
    await app.settle(tester);
  }

  /// The middle of the paragraph's first line, where there is a word.
  Offset inParagraph(WidgetTester tester, int number, {double across = 0.5}) {
    final box = tester.getRect(find.textContaining(paragraph(1, number), findRichText: true).first);
    return Offset(box.left + box.width * across, box.top + 14);
  }

  Finder translation() => find.textContaining('in Turkish');

  testWidgets('a long press on a word shows what it means, with no button to press', (tester) async {
    await openBook(tester);
    expect(translation(), findsNothing);
    await tester.longPressAt(inParagraph(tester, 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(app.translator.asked, hasLength(1));
    expect(app.translator.asked.single, isNot(contains(' ')));
    expect(find.text('${app.translator.asked.single} in Turkish'), findsOneWidget);
    // On the phone it lies along the bottom edge, since the word is higher up.
    expect(tester.getRect(translation()).top, greaterThan(500));
    // And the bar has not come down for that press.
    expect(find.byTooltip('Contents').hitTestable(), findsNothing);
  });

  testWidgets('it lies along the top when the word is low on the screen', (tester) async {
    await openBook(tester);
    await tester.longPressAt(inParagraph(tester, 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(inParagraph(tester, 5).dy, greaterThan(430));
    expect(tester.getRect(translation()).bottom, lessThan(300));
  });

  testWidgets('pressing another word, lower down, moves it out of the way', (tester) async {
    await openBook(tester);
    await tester.longPressAt(inParagraph(tester, 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(translation()).top, greaterThan(500));

    // Without a tap in between: the first word is still selected. This one
    // is in the lower part of the screen, above where the sheet lies.
    final lower = inParagraph(tester, 4, across: 0.05);
    expect(lower.dy, inExclusiveRange(440, 640));
    await tester.longPressAt(lower);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(app.translator.asked.toSet(), hasLength(2));
    expect(tester.getRect(translation()).bottom, lessThan(300));
  });

  testWidgets('a tap elsewhere ends the selection and takes the translation away', (tester) async {
    await openBook(tester);
    await tester.longPressAt(inParagraph(tester, 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(translation(), findsOneWidget);

    await tester.tapAt(inParagraph(tester, 2));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 300));
    expect(translation(), findsNothing);
    expect(find.byTooltip('Contents').hitTestable(), findsNothing);
  });

  testWidgets('dragging the mouse over words shows a card under where it let go', (tester) async {
    await openBook(tester, screen: desktop);
    final from = inParagraph(tester, 3, across: 0.2);
    final to = inParagraph(tester, 3, across: 0.6);
    final mouse = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await mouse.moveTo(Offset.lerp(from, to, 0.5)!);
    await tester.pump();
    await mouse.moveTo(to);
    await tester.pump();
    // Still held down: nothing is asked yet.
    expect(app.translator.asked, isEmpty);
    await mouse.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(app.translator.asked.single, contains(' '));
    final card = tester.getRect(translation());
    expect(card.top, inInclusiveRange(to.dy + 20, to.dy + 60));
    expect(card.center.dx, closeTo(to.dx, 230));
    await mouse.removePointer();
  });

  testWidgets('a single word comes with its other meanings', (tester) async {
    await openBook(tester);
    app.translator.meanings = [
      (kind: 'isim', words: ['konut', 'hane']),
      (kind: 'fiil', words: ['barındırmak']),
    ];
    await tester.longPressAt(inParagraph(tester, 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('konut, hane', findRichText: true), findsOneWidget);
    expect(find.textContaining('barındırmak', findRichText: true), findsOneWidget);
  });

  testWidgets('no connection is said in one line', (tester) async {
    await openBook(tester);
    app.translator.failure = TranslationFailure.noConnection;
    await tester.longPressAt(inParagraph(tester, 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('No connection'), findsOneWidget);
  });

  testWidgets('a tap on the translation copies it', (tester) async {
    await openBook(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.longPressAt(inParagraph(tester, 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(translation());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(copied, '${app.translator.asked.single} in Turkish');
    expect(find.text('Copied'), findsOneWidget);
    // The word is still selected and its translation still there.
    expect(translation(), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Copied'), findsNothing);
  });

  testWidgets("the same word again is answered from the book's own store", (tester) async {
    await openBook(tester);
    await tester.longPressAt(inParagraph(tester, 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tapAt(inParagraph(tester, 2));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.longPressAt(inParagraph(tester, 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(translation(), findsOneWidget);
    expect(app.translator.asked, hasLength(1));
    expect(app.paths.translationFile(meta.hash).existsSync(), isTrue);
  });
}
