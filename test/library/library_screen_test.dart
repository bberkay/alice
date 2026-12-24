import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/paths.dart';
import 'package:alice/app/app_mark.dart';
import 'package:alice/app/settings.dart';
import 'package:alice/book/model.dart';
import 'package:alice/library/library.dart';
import 'package:alice/library/library_screen.dart';
import 'package:alice/main.dart';
import 'package:alice/sync/syncer.dart';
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

  /// Lets the covers be read to the end: for their colours, and to be shown.
  /// Until then their files are open, and Windows does not delete them.
  Future<void> readCovers(WidgetTester tester) async {
    bool read() => library.books.every((book) => library.colourOf(book.hash) != null);
    for (var step = 0; step < 400 && !read(); step++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump();
    }
    expect(read(), isTrue, reason: 'the covers were not read');
    for (var step = 0; step < 5; step++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
  }

  /// Starts the app with three books in its library. [covers] says whether
  /// a picture of each cover gets made, [connected] whether the device syncs,
  /// [read] how far which books have been read, the last of them last.
  Future<void> start(
    WidgetTester tester, {
    bool covers = false,
    bool connected = false,
    Map<String, double> read = const {},
    ({Size size, double pixelRatio}) screen = desktop,
  }) async {
    useScreen(tester, screen);
    folder = Directory.systemTemp.createTempSync('alice-library-');
    addTearDown(() {
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows keeps a folder while a cover in it is being read, and a
        // test may end in the middle of that.
        if (!Platform.isWindows) rethrow;
      }
    });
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
        ('Gün Işığı', 'Sait Faik Abasıyanık'),
        ('A Room', 'Virginia Woolf'),
        ('Walden', null),
      ]) {
        final epub = buildEpub(title: title, author: writer, chapters: {'a.xhtml': xhtml('<p>Text of $title.</p>')});
        books[title] = await library.add(epub, name: '$title.epub');
        // So that each has a later time of adding than the one before.
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      for (final MapEntry(key: title, value: progress) in read.entries) {
        library.saveState(books[title]!.hash, const Position(0, 0), progress);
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
      AliceApp(library: library, settings: Settings(paths.settings), translator: FakeTranslator(), syncer: syncer),
    );
    await tester.pump();
    if (covers) await readCovers(tester);
  }

  Finder cover(String title) => find.byKey(ValueKey(books[title]!.hash));

  testWidgets('shows every book, the one added last first, by name where it has no cover', (tester) async {
    await start(tester);
    // On the cover drawn for it, and under that cover.
    expect(find.descendant(of: cover('Walden'), matching: find.text('Walden')), findsOneWidget);
    expect(find.text('Walden'), findsNWidgets(2));
    expect(find.text('Virginia Woolf'), findsOneWidget);
    expect(tester.getTopLeft(cover('Walden')).dx, lessThan(tester.getTopLeft(cover('A Room')).dx));
    expect(tester.getTopLeft(cover('A Room')).dx, lessThan(tester.getTopLeft(cover('Gün Işığı')).dx));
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
    expect(find.descendant(of: cover('Walden'), matching: find.text('Walden')), findsNothing);
  });

  testWidgets('names each book under its cover, and says how far it has been read', (tester) async {
    // The book read last is at the top, by itself; the one before it is among the others.
    await start(tester, covers: true, read: {'Walden': 0.349, 'A Room': 0.5});
    final name = find.text('Walden');
    expect(name, findsOneWidget);
    // On one line, however long it is, so that the covers stand in even rows.
    expect(tester.widget<Text>(name).maxLines, 1);
    expect(tester.getTopLeft(name).dy, greaterThan(tester.getBottomLeft(cover('Walden')).dy));
    expect(tester.getTopLeft(name).dx, closeTo(tester.getTopLeft(cover('Walden')).dx, 0.5));
    expect(tester.getTopLeft(find.text('34%')).dy, greaterThan(tester.getBottomLeft(name).dy));
    // A book that has not been opened says nothing of how far.
    expect(find.text('Gün Işığı'), findsOneWidget);
    expect(find.text('0%'), findsNothing);
  });

  testWidgets('the book being read says how far in it the reader is and when it was read', (tester) async {
    await start(tester, covers: true, read: {'Walden': 0.349, 'A Room': 0.5});
    expect(find.text('Continue reading'), findsOneWidget);
    final said = find.text('50%  ·  just now', findRichText: true);
    expect(said, findsOneWidget);
    // With the book's name and its writer, over the button.
    expect(tester.getTopLeft(said).dy, greaterThan(tester.getBottomLeft(find.text('Virginia Woolf')).dy));
    expect(tester.getBottomLeft(said).dy, lessThan(tester.getTopLeft(find.text('Continue')).dy));
    expect(tester.getTopLeft(said).dx, tester.getTopLeft(find.text('A Room')).dx);
  });

  testWidgets('the book being read has the same menu as the others, wherever on it the click is', (tester) async {
    await start(tester, covers: true, read: {'A Room': 0.5});
    await tester.tap(find.text('Continue reading'), buttons: kSecondaryButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Remove'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(library.books, hasLength(2));
    expect(find.text('Continue reading'), findsNothing);
  });

  for (final (where, screen) in [('desktop', desktop), ('phone', phone)]) {
    testWidgets('the name and the buttons at the top stand inside the edges of the card under them, $where', (
      tester,
    ) async {
      await start(tester, covers: true, screen: screen, read: {'A Room': 0.5});
      // The card is 4 wider on each side than the covers and the heading over them.
      final card = tester.getTopLeft(find.text('Library')).dx - 4;
      // The leaf comes first, and the name after it.
      final name = tester.getTopLeft(find.byType(AppMark)).dx;
      expect(tester.getTopLeft(find.text('Alice')).dx, greaterThan(tester.getTopRight(find.byType(AppMark)).dx));
      expect(tester.getSize(find.byType(AppMark)), const Size(24, 24));
      final gear = tester.getTopRight(find.byIcon(Icons.settings_outlined)).dx;
      expect(name - card, 6);
      // The gear is drawn a little inside its own square, which makes up the difference.
      expect((screen.size.width - card) - gear, inInclusiveRange(4, 5));
    });
  }

  testWidgets('the name of a long book is cut where its colon is', (tester) async {
    await start(tester, covers: true);
    await tester.runAsync(() async {
      final epub = buildEpub(
        title: 'How the Shelf Was Won: A History of Small Things in Rows',
        chapters: {'a.xhtml': xhtml('<p>Text.</p>')},
      );
      await library.add(epub, name: 'long.epub');
    });
    await tester.pump();
    expect(find.text('How the Shelf Was Won'), findsOneWidget);
  });

  testWidgets('a tap on the name of a book opens it too', (tester) async {
    await start(tester, covers: true);
    await tester.tap(find.text('A Room'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Text of A Room.', findRichText: true), findsOneWidget);
  });

  testWidgets('the names keep to their room when the phone sets letters larger', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await start(tester, covers: true, screen: phone, read: {'Walden': 0.349, 'A Room': 0.5});
    expect(tester.takeException(), isNull);
    expect(find.text('34%'), findsOneWidget);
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
    for (final key in [LogicalKeyboardKey.keyG, LogicalKeyboardKey.keyU, LogicalKeyboardKey.keyN]) {
      await tester.sendKeyEvent(key, character: key.keyLabel.toLowerCase());
    }
    await tester.pump();
    expect(cover('Gün Işığı'), findsOneWidget);
    expect(cover('Walden'), findsNothing);
    expect(find.text('gun'), findsOneWidget);

    // One letter back, and by the writer's name too.
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    for (final letter in ['w', 'o', 'o']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyW, character: letter);
    }
    await tester.pump();
    expect(cover('A Room'), findsOneWidget);
    expect(cover('Gün Işığı'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(cover('Walden'), findsOneWidget);
    expect(cover('Gün Işığı'), findsOneWidget);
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
    // Under its cover and in the menu.
    expect(find.text('A Room'), findsNWidgets(2));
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
    expect(fold('Gün IŞIĞI'), 'gun isigi');
    expect(fold('Işık Çağı'), 'isik cagi');
    expect(fold('Señor Müller'), 'senor muller');
    expect(fold('plain 1984'), 'plain 1984');
  });
}
