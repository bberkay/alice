import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/settings.dart';
import 'package:alice/book/model.dart';
import 'package:alice/library/library.dart';
import 'package:material_ui/material_ui.dart';

import '../support/book_fixture.dart';
import '../support/screens.dart';

/// The y of the top of the paragraph, or null if it is not built.
double? topOf(WidgetTester tester, int chapter, int number) {
  final finder = find.textContaining(paragraph(chapter, number), findRichText: true);
  return finder.evaluate().isEmpty ? null : tester.getTopLeft(finder.first).dy;
}

/// The y of the top of the line that holds the given character of the paragraph.
double lineTopOf(WidgetTester tester, int chapter, int number, int offset) {
  final finder = find.textContaining(paragraph(chapter, number), findRichText: true);
  final text = tester.renderObject<RenderParagraph>(
    find.descendant(of: finder.first, matching: find.byType(RichText), matchRoot: true).first,
  );
  final box = text
      .getBoxesForSelection(
        TextSelection(baseOffset: offset, extentOffset: offset + 1),
        boxHeightStyle: BoxHeightStyle.max,
      )
      .first;
  return text.localToGlobal(Offset(0, box.top)).dy;
}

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
  setUpAll(loadAppFonts);

  late TestApp app;
  late BookMeta meta;

  /// Starts the app with the book added and, if [at] is given, left there.
  Future<void> openBook(WidgetTester tester, {Position? at, ({Size size, double pixelRatio}) screen = phone}) async {
    useScreen(tester, screen);
    app = TestApp.create();
    addTearDown(app.dispose);
    meta = (await tester.runAsync(() => app.library.add(readingBook(), name: 'book.epub')))!;
    if (at != null) app.library.saveState(meta.hash, at, 0);
    await tester.pumpWidget(app.widget);
    await tester.tap(find.byKey(ValueKey(meta.hash)));
    await app.settle(tester);
    await app.settle(tester);
  }

  Future<void> showBar(WidgetTester tester) async {
    await tester.tapAt(const Offset(180, 400));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a new book opens at its beginning', (tester) async {
    await openBook(tester);
    expect(find.text('Chapter 1', findRichText: true), findsOneWidget);
    expect(topOf(tester, 1, 1), isNotNull);
    expect(app.library.stateOf(meta.hash), isNull);
  });

  testWidgets('a book opens where it was left', (tester) async {
    await openBook(tester, at: const Position(1, 20));
    // Block 20 of the second chapter is its twentieth paragraph, after the heading.
    expect(topOf(tester, 2, 20), closeTo(0, 1));
    expect(topOf(tester, 1, 1), isNull);
  });

  testWidgets('it opens on the line that holds the character it was left at', (tester) async {
    final offset = paragraph(2, 20).length - 30;
    await openBook(tester, at: Position(1, 20, offset));
    // The paragraph starts above the screen, and the line is at the top of it.
    expect(topOf(tester, 2, 20), lessThan(-20));
    expect(lineTopOf(tester, 2, 20, offset), closeTo(0, 0.5));
    // Opening a book does not move its place.
    expect(app.library.stateOf(meta.hash)!.position, Position(1, 20, offset));
  });

  testWidgets('leaving and coming back shows the same line', (tester) async {
    await openBook(tester, at: const Position(1, 20));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -777));
    await app.settle(tester);
    final place = app.library.stateOf(meta.hash)!.position;
    expect(place.offset, greaterThan(0));
    final lineTop = lineTopOf(tester, 2, place.block, place.offset);
    expect(lineTop, inInclusiveRange(-40, 0));

    await showBar(tester);
    await tester.tap(find.byTooltip('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(ValueKey(meta.hash)));
    await app.settle(tester);
    await app.settle(tester);
    expect(lineTopOf(tester, 2, place.block, place.offset), closeTo(0, 0.5));
    expect(app.library.stateOf(meta.hash)!.position, place);
  });

  testWidgets('the end of the book is all of it', (tester) async {
    await openBook(tester, at: const Position(2, 30));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -6000));
    await app.settle(tester);
    expect(find.textContaining('Another note.', findRichText: true), findsWidgets);
    expect(app.library.stateOf(meta.hash)!.progress, 1);
  });

  testWidgets('scrolling moves the progress and saves the place', (tester) async {
    await openBook(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await app.settle(tester);

    final state = app.library.stateOf(meta.hash)!;
    expect(state.position.compareTo(const Position(0, 5)), greaterThan(0));
    expect(state.progress, inExclusiveRange(0.01, 0.5));
    expect(state.device, isNotEmpty);
  });

  testWidgets('scrolling back from the middle reaches earlier text', (tester) async {
    await openBook(tester, at: const Position(1, 20));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
    await app.settle(tester);
    expect(topOf(tester, 2, 18), isNotNull);
    expect(app.library.stateOf(meta.hash)!.position.compareTo(const Position(1, 20)), lessThan(0));
  });

  testWidgets('a tap in the middle shows the bar and another hides it', (tester) async {
    await openBook(tester);
    expect(find.byTooltip('Contents').hitTestable(), findsNothing);
    await showBar(tester);
    expect(find.byTooltip('Contents').hitTestable(), findsOneWidget);
    expect(find.textContaining('0% · Chapter 1'), findsOneWidget);
    await showBar(tester);
    expect(find.byTooltip('Contents').hitTestable(), findsNothing);
  });

  testWidgets('the bar goes away by itself', (tester) async {
    await openBook(tester);
    await showBar(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Contents').hitTestable(), findsNothing);
  });

  testWidgets('the contents jump to a chapter, and Back returns', (tester) async {
    await openBook(tester, at: const Position(0, 10));
    await showBar(tester);
    await tester.tap(find.byTooltip('Contents'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Its thirtieth paragraph'), findsOneWidget);

    await tester.tap(find.text('Its thirtieth paragraph'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await app.settle(tester);
    expect(topOf(tester, 3, 30), closeTo(0, 1));

    await tester.tap(find.text('Back to where you were'));
    await app.settle(tester);
    expect(topOf(tester, 1, 10), closeTo(0, 1));
    expect(find.text('Back to where you were').hitTestable(), findsNothing);
  });

  testWidgets('a note number shows its note without leaving the page', (tester) async {
    await openBook(tester);
    await tester.tapAt(linkAt(tester, '¹'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('This is the note for the first chapter.', findRichText: true), findsOneWidget);
    expect(topOf(tester, 1, 1), isNotNull);
  });

  testWidgets('a link inside the book jumps there', (tester) async {
    await openBook(tester);
    await tester.tapAt(linkAt(tester, 'Onwards'));
    await app.settle(tester);
    expect(topOf(tester, 3, 30), closeTo(0, 1));
    expect(find.text('Back to where you were').hitTestable(), findsOneWidget);
  });

  testWidgets('a new text size keeps the same paragraph at the top', (tester) async {
    await openBook(tester, at: const Position(1, 20));
    final before = tester.getSize(find.textContaining(paragraph(2, 20), findRichText: true).first).height;
    await showBar(tester);
    await tester.tap(find.byTooltip('Larger text'));
    await tester.tap(find.byTooltip('Larger text'));
    await app.settle(tester);

    expect(app.settings.textSize, 20);
    expect(topOf(tester, 2, 20), closeTo(0, 1));
    expect(app.library.stateOf(meta.hash)!.position, const Position(1, 20));
    expect(tester.getSize(find.textContaining(paragraph(2, 20), findRichText: true).first).height, greaterThan(before));
  });

  testWidgets('a new width keeps the same line at the top', (tester) async {
    // On a wide window the hundredth character is in the paragraph's second line.
    const place = Position(1, 20, 100);
    await openBook(tester, at: place, screen: desktop);
    expect(topOf(tester, 2, 20), lessThan(-20));
    expect(lineTopOf(tester, 2, 20, 100), closeTo(0, 0.5));

    // Narrower and narrower, as when a window is dragged smaller.
    for (final width in [1100.0, 900.0, 700.0, 520.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pump();
      expect(lineTopOf(tester, 2, place.block, place.offset), closeTo(0, 0.5), reason: 'at $width wide');
    }
    await app.settle(tester);
    expect(app.library.stateOf(meta.hash)!.position, place);
  });

  double pixels(WidgetTester tester) => tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;

  testWidgets('the mouse wheel glides the text and the place follows', (tester) async {
    await openBook(tester, screen: desktop);
    final start = pixels(tester);
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(const Offset(640, 400)));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 53)));
    await tester.pump();
    // It sets off at once, and gently: the first frame moves it a little.
    expect(pixels(tester), inExclusiveRange(start + 1, start + 12));
    await tester.pump(const Duration(milliseconds: 100));
    expect(pixels(tester), inExclusiveRange(start + 53, start + 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(pixels(tester), closeTo(start + 106, 0.01));

    // Notches in quick succession add up, and the text never stops in between.
    var last = pixels(tester);
    var slowest = double.infinity;
    for (var notch = 0; notch < 6; notch++) {
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 53)));
      for (var frame = 0; frame < 3; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (notch > 0 && pixels(tester) - last < slowest) slowest = pixels(tester) - last;
        last = pixels(tester);
      }
    }
    expect(slowest, greaterThan(15));
    await tester.pump(const Duration(milliseconds: 500));
    await app.settle(tester);
    expect(pixels(tester), closeTo(start + 7 * 106, 0.01));
    expect(app.library.stateOf(meta.hash)!.position.compareTo(const Position(0, 3)), greaterThan(0));
  });

  testWidgets('the keyboard moves through the book', (tester) async {
    await openBook(tester, screen: desktop);
    final start = pixels(tester);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    await press(LogicalKeyboardKey.pageDown);
    expect(pixels(tester), closeTo(start + 720, 0.01));
    await press(LogicalKeyboardKey.space);
    expect(pixels(tester), closeTo(start + 1440, 0.01));
    await press(LogicalKeyboardKey.pageUp);
    expect(pixels(tester), closeTo(start + 720, 0.01));
    await press(LogicalKeyboardKey.arrowDown);
    expect(pixels(tester), closeTo(start + 720 + 18 * 1.65 * 3, 0.01));
    await app.settle(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await app.settle(tester);
    expect(find.text('Chapter 1', findRichText: true), findsOneWidget);
    expect(find.text('Back to where you were').hitTestable(), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.equal);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(app.settings.textSize, 19);
  });

  testWidgets('the wheel stops at the end of the book and the text can be clicked while it glides', (tester) async {
    await openBook(tester, at: const Position(3), screen: desktop);
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(const Offset(640, 400)));
    for (var notch = 0; notch < 30; notch++) {
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -53)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // While it glides, the text still takes the mouse.
    final shield = find.descendant(of: find.byType(Scrollable).first, matching: find.byType(IgnorePointer)).first;
    expect(tester.widget<IgnorePointer>(shield).ignoring, isFalse);
    for (var notch = 0; notch < 200; notch++) {
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 530)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(seconds: 1));
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(position.pixels, closeTo(position.maxScrollExtent, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the mouse brings the bar down from the top edge', (tester) async {
    await openBook(tester, screen: desktop);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(640, 400));
    addTearDown(mouse.removePointer);
    await tester.pump();
    expect(find.byTooltip('Contents').hitTestable(), findsNothing);

    await mouse.moveTo(const Offset(640, 4));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Contents').hitTestable(), findsOneWidget);
    // It stays for as long as the mouse is on it.
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Contents').hitTestable(), findsOneWidget);

    await mouse.moveTo(const Offset(640, 400));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Contents').hitTestable(), findsNothing);
  });

  testWidgets('the mouse shows a text cursor over text and a hand over links', (tester) async {
    await openBook(tester, screen: desktop);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 400));
    addTearDown(mouse.removePointer);
    MouseCursor cursor() => RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1)!;

    await mouse.moveTo(tester.getCenter(find.textContaining(paragraph(1, 5), findRichText: true).first));
    await tester.pump();
    expect(cursor(), SystemMouseCursors.text);

    await mouse.moveTo(linkAt(tester, 'Onwards'));
    await tester.pump();
    expect(cursor(), SystemMouseCursors.click);
  });

  testWidgets('the theme button switches between light and dark', (tester) async {
    await openBook(tester);
    await showBar(tester);
    await tester.tap(find.byTooltip('Dark'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(app.settings.theme, ThemeChoice.dark);
    expect(Theme.of(tester.element(find.byType(Scaffold).first)).brightness, Brightness.dark);
    await tester.tap(find.byTooltip('Light'));
    await tester.pump();
    expect(app.settings.theme, ThemeChoice.light);
  });

  testWidgets('going back to the library keeps the place for next time', (tester) async {
    await openBook(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -6000));
    await app.settle(tester);
    await showBar(tester);
    await tester.tap(find.byTooltip('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(ValueKey(meta.hash)), findsOneWidget);
    expect(app.library.stateOf(meta.hash)!.progress, greaterThan(0));
  });
}
