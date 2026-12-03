import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/app/paths.dart';
import 'package:leaf/app/settings.dart';
import 'package:leaf/library/library.dart';
import 'package:leaf/library/library_screen.dart';
import 'package:leaf/main.dart';
import 'package:leaf/sync/syncer.dart';
import 'package:material_ui/material_ui.dart';

import '../support/epub_fixture.dart';
import '../support/fake_remote.dart';
import '../support/fake_translator.dart';
import '../support/screens.dart';

/// The smallest picture there is: one transparent pixel.
final onePixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

void main() {
  setUpAll(loadAppFonts);

  late Directory folder;
  late AppPaths paths;
  late Library library;
  late Map<String, BookMeta> books;
  late FakeRemote remote;
  late Syncer syncer;

  /// Starts the app with three books in its library. [covers] says whether
  /// a picture of each cover gets made, [connected] whether the device syncs.
  Future<void> start(
    WidgetTester tester, {
    bool covers = false,
    bool connected = false,
    ({Size size, double pixelRatio}) screen = desktop,
  }) async {
    useScreen(tester, screen);
    folder = Directory.systemTemp.createTempSync('leaf-library-');
    addTearDown(() => folder.deleteSync(recursive: true));
    paths = AppPaths(folder)..create();
    library = Library(
      paths,
      makeCover: (paths, meta) async {
        if (!covers) return false;
        paths.coverFile(meta.hash).writeAsBytesSync(onePixel);
        return true;
      },
    );
    books = {};
    await tester.runAsync(() async {
      for (final (title, writer) in [
        ('Dünya Tarihi', 'İlber Ortaylı'),
        ('A Room', 'Virginia Woolf'),
        ('Walden', null),
      ]) {
        final epub = buildEpub(title: title, author: writer, chapters: {'a.xhtml': xhtml('<p>Text of $title.</p>')});
        books[title] = await library.add(epub, name: '$title.epub');
        // So that each has a later time of adding than the one before.
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    remote = FakeRemote();
    syncer = Syncer(
      library,
      connection: connected ? TestApp.testConnection : null,
      runner: runHere(remote),
      metered: () async => false,
    );
    addTearDown(syncer.dispose);
    await tester.pumpWidget(
      LeafApp(library: library, settings: Settings(paths.settings), translator: FakeTranslator(), syncer: syncer),
    );
    await tester.pump();
  }

  Finder cover(String title) => find.byKey(ValueKey(books[title]!.hash));

  testWidgets('shows every book, the one added last first, by name where it has no cover', (tester) async {
    await start(tester);
    expect(find.text('Walden'), findsOneWidget);
    expect(find.text('Virginia Woolf'), findsOneWidget);
    expect(tester.getTopLeft(cover('Walden')).dx, lessThan(tester.getTopLeft(cover('A Room')).dx));
    expect(tester.getTopLeft(cover('A Room')).dx, lessThan(tester.getTopLeft(cover('Dünya Tarihi')).dx));
    // Covers are half again as tall as they are wide.
    final size = tester.getSize(cover('Walden'));
    expect(size.height / size.width, closeTo(1.5, 0.01));
  });

  testWidgets('has three covers across on the phone', (tester) async {
    await start(tester, screen: phone);
    final tops = {for (final title in books.keys) tester.getTopLeft(cover(title)).dy};
    expect(tops, hasLength(1));
    expect(tester.getSize(cover('Walden')).width, inInclusiveRange(95, 110));
  });

  testWidgets('shows the picture of a cover once there is one', (tester) async {
    await start(tester, covers: true);
    expect(find.descendant(of: cover('Walden'), matching: find.byType(Image)), findsOneWidget);
    expect(find.text('Walden'), findsNothing);
  });

  testWidgets('a tap opens the book', (tester) async {
    await start(tester);
    await tester.tap(cover('A Room'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Text of A Room.', findRichText: true), findsOneWidget);
  });

  testWidgets('typing narrows the covers down, whatever the marks on the letters', (tester) async {
    await start(tester);
    for (final key in [LogicalKeyboardKey.keyD, LogicalKeyboardKey.keyU, LogicalKeyboardKey.keyN]) {
      await tester.sendKeyEvent(key, character: key.keyLabel.toLowerCase());
    }
    await tester.pump();
    expect(cover('Dünya Tarihi'), findsOneWidget);
    expect(cover('Walden'), findsNothing);
    expect(find.text('dun'), findsOneWidget);

    // One letter back, and by the writer's name too.
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    for (final letter in ['w', 'o', 'o']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyW, character: letter);
    }
    await tester.pump();
    expect(cover('A Room'), findsOneWidget);
    expect(cover('Dünya Tarihi'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(cover('Walden'), findsOneWidget);
    expect(cover('Dünya Tarihi'), findsOneWidget);
  });

  testWidgets('Enter opens the first book that is left', (tester) async {
    await start(tester);
    for (final letter in ['w', 'a', 'l']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyW, character: letter);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Text of Walden.', findRichText: true), findsOneWidget);
  });

  testWidgets('typing what no book has says so', (tester) async {
    await start(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ, character: 'z');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ, character: 'q');
    await tester.pump();
    expect(find.text('No book has that in its title'), findsOneWidget);
  });

  testWidgets('a right click names the book and removes it', (tester) async {
    await start(tester, covers: true);
    final hash = books['A Room']!.hash;
    await tester.tap(cover('A Room'), buttons: kSecondaryButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('A Room'), findsOneWidget);
    expect(find.text('Virginia Woolf'), findsOneWidget);

    await tester.tap(find.text('Remove'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(ValueKey(hash)), findsNothing);
    expect(cover('Walden'), findsOneWidget);
    expect(paths.bookFile(hash, 'epub').existsSync(), isFalse);
    expect(paths.coverFile(hash).existsSync(), isFalse);
    expect(paths.parsedFolder(hash).existsSync(), isFalse);
    // Only its details stay, marked as removed, for the other device to learn of it.
    final after = Library(paths);
    expect(after.books, hasLength(2));
    expect(after.removed.single.hash, hash);
  });

  testWidgets('a long press brings the same menu on the phone', (tester) async {
    await start(tester, screen: phone);
    await tester.longPress(cover('Walden'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Remove'), findsOneWidget);
    // A tap elsewhere leaves the book where it is.
    await tester.tapAt(const Offset(10, 700));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(cover('Walden'), findsOneWidget);
  });

  test('typed letters are compared without capitals or marks', () {
    expect(fold('Dünya TARİHİ'), 'dunya tarihi');
    expect(fold('Işık Çağı'), 'isik cagi');
    expect(fold('Señor Müller'), 'senor muller');
    expect(fold('plain 1984'), 'plain 1984');
  });
}
