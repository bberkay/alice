// Pictures of the whole app with the owner's own books in the library, light
// and dark, on the phone and on the desktop: for seeing a change of design
// whole. They show covers and book text, so they go to a folder outside the
// repository, named by LEAF_SHOTS. Skipped without it.
//
//   LEAF_SHOTS=/tmp/design flutter test test/visual/design_test.dart
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/app/settings.dart';
import 'package:leaf/book/model.dart';
import 'package:leaf/library/library.dart';
import 'package:material_ui/material_ui.dart';

import '../support/epub_fixture.dart';
import '../support/screens.dart';

void main() {
  final shots = Platform.environment['LEAF_SHOTS'];
  final folder = Directory('${Platform.environment['HOME']}/Books');
  final skip = shots == null || !folder.existsSync();
  final files = skip
      ? <File>[]
      : (folder.listSync().whereType<File>().where((file) => file.path.toLowerCase().endsWith('.epub')).toList()
          ..sort((a, b) => a.path.compareTo(b.path)));

  setUpAll(loadAppFonts);

  /// Starts the app with the owner's EPUBs and a few books that have no
  /// cover, the one whose file is named with [reading] a third read and a
  /// few of the others read some way before it. Returns that one.
  Future<(TestApp, BookMeta)> start(
    WidgetTester tester,
    ({Size size, double pixelRatio}) screen, {
    required bool dark,
    String reading = 'Start with You',
  }) async {
    useScreen(tester, screen);
    final app = TestApp.create(connected: true);
    addTearDown(app.dispose);
    if (dark) app.settings.theme = ThemeChoice.dark;
    app.translator
      ..says = ((text) => 'üzüntüler')
      ..meanings = [
        (kind: 'isim', words: ['keder', 'acı', 'dert', 'elem']),
        (kind: 'fiil', words: ['üzülmek', 'kederlenmek']),
      ];
    late BookMeta read;
    final others = <BookMeta>[];
    await tester.runAsync(() async {
      Future<void> made(String title, String author) async {
        await app.library.add(
          buildEpub(title: title, author: author, chapters: {'a.xhtml': xhtml('<p>$title</p>')}),
          name: '$title.epub',
        );
      }

      for (final (index, file) in files.indexed) {
        if (index == 3) await made('Saatleri Ayarlama Enstitüsü', 'Ahmet Hamdi Tanpınar');
        if (index == 6) await made('Walden', 'Henry David Thoreau');
        final meta = await app.library.add(await file.readAsBytes(), name: file.path);
        file.path.contains(reading) ? read = meta : others.add(meta);
        // So that each was added a moment after the one before.
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await made('A Room of One’s Own', 'Virginia Woolf');
      for (final (index, progress) in [0.07, 0.62, 0.914, 0.28].indexed) {
        if (index * 2 < others.length) app.library.saveState(others[index * 2].hash, Position.start, progress);
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final chapters = (await app.library.open(read)).index.chapters.length;
      app.library.saveState(read.hash, Position((chapters * 0.34).floor(), 3), 0.34);
      // The covers are made after the books are in, and their colours after that.
      for (var wait = 0; wait < 60; wait++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final covers = app.library.books.where((book) => app.library.coverOf(book.hash).existsSync()).length;
        if (covers >= files.length && app.library.colourOf(read.hash) != null) break;
      }
    });
    await tester.pumpWidget(app.widget);
    await app.settle(tester, const Duration(milliseconds: 400));
    await app.settle(tester);
    return (app, read);
  }

  if (skip) {
    test('pictures of the design', skip: "set LEAF_SHOTS to a folder, with the owner's books in ~/Books", () {});
    return;
  }

  for (final dark in [false, true]) {
    final name = dark ? 'dark' : 'light';

    testWidgets('$name on the phone', (tester) async {
      // Tests draw shadows as hard edges unless told otherwise, and here
      // the shadows are part of what is being looked at.
      debugDisableShadows = false;
      final (app, reading) = await start(tester, phone, dark: dark);
      await app.shoot(tester, '$shots/$name-phone-library.png');

      await tester.tap(find.byKey(ValueKey(reading.hash)));
      await app.settle(tester, const Duration(milliseconds: 600));
      await app.settle(tester);
      await tester.tapAt(const Offset(180, 400));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 300));
      await app.shoot(tester, '$shots/$name-phone-bar.png');
      await tester.tapAt(const Offset(180, 400));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 300));

      // A word marked with the mouse, which brings no menu of the phone's
      // own with it: the picture is of Feather's part.
      await tester.tapAt(const Offset(165, 201), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(const Offset(165, 201), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await app.shoot(tester, '$shots/$name-phone-translation.png');
      await tester.tapAt(const Offset(180, 120));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await app.back(tester);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Sync now'));
      await app.until(tester, () => app.syncer.lastSynced != null && !app.syncer.running);
      await tester.pump(const Duration(seconds: 2));
      await app.until(tester, () => !app.syncer.running);
      await app.shoot(tester, '$shots/$name-phone-settings.png');
      debugDisableShadows = true;
    });
  }

  testWidgets('on the desktop', (tester) async {
    debugDisableShadows = false;
    final (app, _) = await start(tester, desktop, dark: false);
    await app.shoot(tester, '$shots/light-desktop-library.png');
    await tester.tap(find.byTooltip('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Sync now'));
    await app.until(tester, () => app.syncer.lastSynced != null && !app.syncer.running);
    await tester.pump(const Duration(seconds: 2));
    await app.until(tester, () => !app.syncer.running);
    await app.shoot(tester, '$shots/light-desktop-settings.png');
    debugDisableShadows = true;
  });

  // The book being read lies on a ground the colour of its own cover.
  for (final (name, reading) in [('a', '1984'), ('b', 'Precolonial'), ('c', 'Bhagavadgita'), ('d', 'Zen Mind')]) {
    for (final dark in [false, true]) {
      testWidgets('the ground under book $name${dark ? ', dark' : ''}', (tester) async {
        debugDisableShadows = false;
        final (app, read) = await start(tester, phone, dark: dark, reading: reading);
        await app.shoot(tester, '$shots/ground-$name-${dark ? 'dark' : 'light'}-library.png');
        if (!dark) {
          await tester.tap(find.byKey(ValueKey(read.hash)));
          await app.settle(tester, const Duration(milliseconds: 600));
          await app.settle(tester);
          await tester.tapAt(const Offset(180, 400));
          await tester.pump(const Duration(milliseconds: 60));
          await tester.pump(const Duration(milliseconds: 300));
          await app.shoot(tester, '$shots/ground-$name-light-bar.png');
        }
        debugDisableShadows = true;
      });
    }
  }
}
