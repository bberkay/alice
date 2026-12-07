// Draws the reader with the owner's own books and saves pictures of it, for
// looking at. The pictures show book text, so they go to a folder outside the
// repository, named by ALICE_SHOTS. Skipped without it.
//
//   ALICE_SHOTS=/tmp/shots flutter test test/visual/real_books_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/settings.dart';
import 'package:alice/book/model.dart';
import 'package:alice/library/library.dart';
import 'package:material_ui/material_ui.dart';

import '../support/screens.dart';

void main() {
  final shots = Platform.environment['ALICE_SHOTS'];
  final folder = Directory('${Platform.environment['HOME']}/Books');
  final skip = shots == null || !folder.existsSync();
  final books = skip
      ? <File>[]
      : (folder.listSync().whereType<File>().where((file) => file.path.toLowerCase().endsWith('.epub')).toList()
          ..sort((a, b) => a.path.compareTo(b.path)));

  setUpAll(loadAppFonts);

  /// Adds the book to a fresh library and starts the app on its list.
  Future<(TestApp, BookMeta, int)> start(WidgetTester tester, File file) async {
    final app = TestApp.create();
    addTearDown(app.dispose);
    late BookMeta meta;
    late int chapters;
    await tester.runAsync(() async {
      meta = await app.library.add(await file.readAsBytes(), name: file.path);
      chapters = (await app.library.open(meta)).index.chapters.length;
    });
    await tester.pumpWidget(app.widget);
    return (app, meta, chapters);
  }

  /// Opens the book from the list at the chapter that far through it.
  Future<void> read(WidgetTester tester, TestApp app, BookMeta meta, int chapter) async {
    app.library.saveState(meta.hash, Position(chapter), 0);
    await tester.pump();
    await tester.tap(find.byKey(ValueKey(meta.hash)));
    await app.settle(tester, const Duration(milliseconds: 600));
    await app.settle(tester);
  }

  Future<void> leave(WidgetTester tester) async {
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  if (skip) {
    test("pictures of the owner's books", skip: 'set ALICE_SHOTS to a folder to run this', () {});
    return;
  }

  for (final (index, file) in books.indexed) {
    final number = (index + 1).toString().padLeft(2, '0');

    testWidgets('book $number on the phone', (tester) async {
      useScreen(tester, phone);
      final (app, meta, chapters) = await start(tester, file);
      for (final (name, part) in [('a', 0.0), ('b', 0.3), ('c', 0.6), ('d', 0.9)]) {
        await read(tester, app, meta, (chapters * part).floor());
        await app.shoot(tester, '$shots/phone-$number-$name.png');
        await leave(tester);
      }
    });

    testWidgets('book $number on the desktop', (tester) async {
      useScreen(tester, desktop);
      final (app, meta, chapters) = await start(tester, file);
      await read(tester, app, meta, chapters ~/ 2);
      await app.shoot(tester, '$shots/desktop-$number.png');
    });
  }

  testWidgets('the bar, the dark and the contents', (tester) async {
    useScreen(tester, phone);
    final (app, meta, chapters) = await start(tester, books.first);
    await read(tester, app, meta, chapters ~/ 2);

    await tester.tapAt(const Offset(180, 400));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 300));
    await app.shoot(tester, '$shots/bar-light.png');

    app.settings.theme = ThemeChoice.dark;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await app.shoot(tester, '$shots/bar-dark.png');

    await tester.tap(find.byIcon(Icons.toc));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await app.shoot(tester, '$shots/contents-dark.png');
  });

  testWidgets('larger text', (tester) async {
    useScreen(tester, phone);
    final (app, meta, chapters) = await start(tester, books.last);
    app.settings.stepTextSize(3);
    await read(tester, app, meta, chapters ~/ 2);
    await app.shoot(tester, '$shots/large-text.png');
  });
}
