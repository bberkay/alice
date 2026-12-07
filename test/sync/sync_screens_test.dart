import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/ago.dart';
import 'package:alice/app/paths.dart';
import 'package:alice/app/settings.dart';
import 'package:alice/book/model.dart';
import 'package:alice/library/library.dart';
import 'package:alice/sync/remote.dart';
import 'package:alice/sync/setup_code.dart';
import 'package:alice/sync/sync_engine.dart';
import 'package:material_ui/material_ui.dart';

import '../library/library_screen_test.dart' show onePixel;
import '../support/book_fixture.dart';
import '../support/fake_remote.dart';
import '../support/screens.dart';

/// The y of the top of the paragraph, or null if it is not built.
double? topOf(WidgetTester tester, int chapter, int number) {
  final finder = find.textContaining(paragraph(chapter, number), findRichText: true);
  return finder.evaluate().isEmpty ? null : tester.getTopLeft(finder.first).dy;
}

void main() {
  setUpAll(loadAppFonts);

  /// A storage into which a phone has put the book for reading tests, left
  /// at [place].
  Future<(FakeRemote, BookMeta)> phoneHasABook(WidgetTester tester, {Position place = const Position(1, 20)}) async {
    final remote = FakeRemote();
    final folder = Directory.systemTemp.createTempSync('alice-other-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final meta = await tester.runAsync(() async {
      final phone = Library(
        AppPaths(folder)..create(),
        device: 'phone',
        makeCover: (paths, meta) async {
          paths.coverFile(meta.hash).writeAsBytesSync(onePixel);
          return true;
        },
      );
      final meta = await phone.add(readingBook(), name: 'book.epub');
      phone.saveState(meta.hash, place, 0.5);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await SyncEngine(phone.paths, remote).run();
      return meta;
    });
    return (remote, meta!);
  }

  /// What the phone's reader would have saved, arriving here by a sync.
  void arrive(TestApp app, String hash, Position position) {
    final state = ReadingState(
      position: position,
      progress: 0.5,
      updated: DateTime.now().add(const Duration(seconds: 1)),
      device: 'phone',
    );
    app.paths.stateFile(hash).writeAsStringSync(jsonEncode(state.toJson()));
    app.library.refresh([hash]);
  }

  const offer = 'Continued from the phone · Undo';

  group('a book the other device has', () {
    testWidgets('is shown paler until it is here, and is fetched by opening it', (tester) async {
      useScreen(tester, phone);
      final (remote, meta) = await phoneHasABook(tester);
      // On mobile data, where books do not come by themselves.
      final app = TestApp.create(connected: true, metered: true, remote: remote, device: 'desktop');
      addTearDown(app.dispose);
      await tester.pumpWidget(app.widget);
      expect(find.text('Add a book with +'), findsOneWidget);

      await tester.runAsync(app.syncer.sync);
      await app.settle(tester);
      final cover = find.byKey(ValueKey(meta.hash));
      expect(cover, findsOneWidget);
      expect(app.library.isHere(app.library.books.single), isFalse);
      expect(tester.widget<Image>(find.descendant(of: cover, matching: find.byType(Image))).color, isNotNull);

      await tester.tap(cover);
      await app.until(tester, () => topOf(tester, 2, 20) != null);
      // Fetched, and open where the phone left it.
      expect(remote.fetched, ['books/${meta.hash}.epub']);
      expect(topOf(tester, 2, 20), closeTo(0, 1));

      await app.back(tester);
      expect(tester.widget<Image>(find.descendant(of: cover, matching: find.byType(Image))).color, isNull);
    });

    testWidgets('that is not in the storage yet says so when it is opened', (tester) async {
      useScreen(tester, phone);
      final (remote, meta) = await phoneHasABook(tester);
      remote.files.remove('books/${meta.hash}.epub');
      final app = TestApp.create(connected: true, remote: remote);
      addTearDown(app.dispose);
      await tester.pumpWidget(app.widget);
      await tester.runAsync(app.syncer.sync);
      await app.settle(tester);

      await tester.tap(find.byKey(ValueKey(meta.hash)));
      await app.until(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
      expect(find.text('This book has not come from the other device yet'), findsOneWidget);
      expect(find.byKey(ValueKey(meta.hash)), findsOneWidget);
    });
  });

  group('a book read on on the other device', () {
    late TestApp app;
    late BookMeta meta;

    /// Starts the app with the book left at [at] on this device. If [later]
    /// is given, the phone's later place has come before the book is opened.
    Future<void> openBook(WidgetTester tester, {required Position at, Position? later}) async {
      useScreen(tester, phone);
      app = TestApp.create();
      addTearDown(app.dispose);
      meta = (await tester.runAsync(() => app.library.add(readingBook(), name: 'book.epub')))!;
      app.library.saveState(meta.hash, at, 0.1);
      if (later != null) arrive(app, meta.hash, later);
      await tester.pumpWidget(app.widget);
      await tester.tap(find.byKey(ValueKey(meta.hash)));
      await app.settle(tester);
      await app.settle(tester);
    }

    testWidgets('opens where that device left it, and offers the way back', (tester) async {
      await openBook(tester, at: const Position(0, 5), later: const Position(1, 20));
      expect(topOf(tester, 2, 20), closeTo(0, 1));
      expect(find.text(offer).hitTestable(), findsOneWidget);
      // Having followed is not reading: the place is still the phone's.
      expect(app.library.stateOf(meta.hash)!.device, 'phone');

      await tester.tap(find.text(offer));
      await app.settle(tester);
      expect(topOf(tester, 1, 5), closeTo(0, 1));
      expect(find.text(offer).hitTestable(), findsNothing);
      // Going back is this device's choice, and now the newest place.
      final state = app.library.stateOf(meta.hash)!;
      expect(state.position, const Position(0, 5));
      expect(state.device, 'desktop');
    });

    testWidgets('makes that offer once, and not for long', (tester) async {
      await openBook(tester, at: const Position(0, 5), later: const Position(1, 20));
      expect(find.text(offer).hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 16));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(offer).hitTestable(), findsNothing);

      await app.back(tester);
      await tester.tap(find.byKey(ValueKey(meta.hash)));
      await app.settle(tester);
      expect(topOf(tester, 2, 20), closeTo(0, 1));
      expect(find.text(offer).hitTestable(), findsNothing);
    });

    testWidgets('while it lies open here moves the page there, and can be undone', (tester) async {
      await openBook(tester, at: const Position(0, 5));
      expect(topOf(tester, 1, 5), closeTo(0, 1));
      expect(find.text(offer).hitTestable(), findsNothing);

      arrive(app, meta.hash, const Position(2, 10));
      await app.settle(tester);
      expect(topOf(tester, 3, 10), closeTo(0, 1));
      expect(find.text(offer).hitTestable(), findsOneWidget);
      expect(app.library.stateOf(meta.hash)!.device, 'phone');

      await tester.tap(find.text(offer));
      await app.settle(tester);
      expect(topOf(tester, 1, 5), closeTo(0, 1));
      expect(app.library.stateOf(meta.hash)!.device, 'desktop');
    });

    testWidgets('to the place this device is at already changes nothing on screen', (tester) async {
      await openBook(tester, at: const Position(0, 5));
      arrive(app, meta.hash, const Position(0, 5));
      await app.settle(tester);
      expect(topOf(tester, 1, 5), closeTo(0, 1));
      expect(find.text(offer).hitTestable(), findsNothing);
      // And opening it the next time offers nothing either.
      await app.back(tester);
      await tester.tap(find.byKey(ValueKey(meta.hash)));
      await app.settle(tester);
      expect(find.text(offer).hitTestable(), findsNothing);
    });
  });

  group('the settings page', () {
    /// Makes the clipboard hold [text], and returns what the app copies.
    List<String> clipboard(WidgetTester tester, String text) {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': text};
        if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      return copied;
    }

    Future<TestApp> open(
      WidgetTester tester, {
      required bool connected,
      ({Size size, double pixelRatio}) screen = phone,
    }) async {
      useScreen(tester, screen);
      final app = TestApp.create(connected: connected);
      addTearDown(app.dispose);
      await tester.pumpWidget(app.widget);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump();
      return app;
    }

    testWidgets('makes the app light or dark, or hands that back to the device', (tester) async {
      final app = await open(tester, connected: false);
      Brightness shown() => Theme.of(tester.element(find.text('Appearance'))).brightness;
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pump();
      expect(app.settings.theme, ThemeChoice.system);
      expect(shown(), Brightness.light);

      await tester.tap(find.text('Dark'));
      await tester.pump();
      expect(app.settings.theme, ThemeChoice.dark);
      expect(shown(), Brightness.dark);

      // Back in the device's hands, it follows the device from then on.
      await tester.tap(find.text('System'));
      await tester.pump();
      expect(app.settings.theme, ThemeChoice.system);
      expect(shown(), Brightness.light);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pump();
      expect(shown(), Brightness.dark);
      // And still does after the app has been started again.
      expect(Settings(app.paths.settings).theme, ThemeChoice.system);

      await tester.tap(find.text('Light'));
      await tester.pump();
      expect(shown(), Brightness.light);
      expect(Settings(app.paths.settings).theme, ThemeChoice.light);
    });

    testWidgets('on a device that does not sync takes a setup code from what was copied', (tester) async {
      final app = await open(tester, connected: false);
      expect(find.text('This device keeps its books to itself'), findsOneWidget);

      clipboard(tester, 'not a code at all');
      await tester.tap(find.text('Paste the code'));
      await app.settle(tester);
      expect(find.text('That is not a setup code'), findsOneWidget);
      expect(app.syncer.connected, isFalse);

      final code = writeSetupCode(TestApp.testConnection);
      clipboard(tester, code);
      app.remote.offline = true;
      await tester.tap(find.text('Paste the code'));
      await app.settle(tester);
      expect(find.text('No connection'), findsOneWidget);

      app.remote.offline = false;
      await tester.tap(find.text('Paste the code'));
      await app.until(tester, () => app.syncer.lastSynced != null);
      expect(app.syncer.connected, isTrue);
      expect(find.text('Sync now'), findsOneWidget);
      expect(find.textContaining('Last synced just now'), findsOneWidget);
    });

    testWidgets('says that all is in sync and when it last synced on one line, where there is room', (tester) async {
      final app = await open(tester, connected: true, screen: desktop);
      await tester.tap(find.text('Sync now'));
      await app.until(tester, () => app.syncer.lastSynced != null);
      expect(find.text('Everything is in sync  ·  Last synced just now'), findsOneWidget);
    });

    testWidgets('on a device that syncs says when it last did, and syncs when asked', (tester) async {
      final app = await open(tester, connected: true);
      expect(find.textContaining('Not synced yet'), findsOneWidget);

      await tester.tap(find.text('Sync now'));
      await app.until(tester, () => app.syncer.lastSynced != null);
      expect(app.remote.lists, 1);
      // One under the other, the phone's card being too narrow for both on a line.
      expect(find.text('Everything is in sync'), findsOneWidget);
      expect(find.text('Last synced just now'), findsOneWidget);

      app.remote.refusal = const RemoteFailure('The storage does not accept this key (403)');
      await tester.tap(find.text('Sync now'));
      await app.until(tester, () => app.syncer.failure != null);
      expect(find.textContaining('The storage does not accept this key (403)'), findsOneWidget);
      // The gear in the library says so too.
      await app.back(tester);
      expect(
        find.byWidgetPredicate((widget) => widget is Container && widget.constraints?.maxWidth == 8),
        findsOneWidget,
      );
    });

    testWidgets('shows the code for another device only when asked, and copies it', (tester) async {
      final app = await open(tester, connected: true);
      final copied = clipboard(tester, '');
      expect(find.text('Copy the code'), findsNothing);

      await tester.ensureVisible(find.text('Show the code'));
      await tester.pump();
      await tester.tap(find.text('Show the code'));
      await tester.pump();
      // The code is a tall picture: what is under it is a scroll away.
      await tester.ensureVisible(find.text('Copy the code'));
      await tester.pump();
      await tester.tap(find.text('Copy the code'));
      await tester.pump();
      expect(copied.single, app.syncer.setupCode);
      expect(readSetupCode(copied.single)!.bucket, TestApp.testConnection.bucket);
      expect(find.text('Copied'), findsOneWidget);

      await tester.ensureVisible(find.text('Hide the code'));
      await tester.pump();
      await tester.tap(find.text('Hide the code'));
      await tester.pump();
      expect(find.text('Copied'), findsNothing);
    });

    test('says how long ago in words', () {
      final now = DateTime(2026, 12, 3, 12);
      String of(Duration passed) => ago(now.subtract(passed), now: now);
      expect(of(const Duration(seconds: 20)), 'just now');
      expect(of(const Duration(minutes: 1, seconds: 30)), 'a minute ago');
      expect(of(const Duration(minutes: 12)), '12 minutes ago');
      expect(of(const Duration(hours: 1, minutes: 5)), 'an hour ago');
      expect(of(const Duration(hours: 7)), '7 hours ago');
      expect(of(const Duration(hours: 30)), 'yesterday');
      expect(of(const Duration(days: 4)), '4 days ago');
      // Further back, as when a book was last read.
      expect(of(const Duration(days: 9)), 'a week ago');
      expect(of(const Duration(days: 23)), '3 weeks ago');
      expect(of(const Duration(days: 60)), '4 October');
      expect(of(const Duration(days: 400)), 'October 2025');
    });
  });

  group('leaving the app', () {
    late TestApp app;
    late BookMeta meta;

    Future<void> startReading(WidgetTester tester) async {
      useScreen(tester, phone);
      app = TestApp.create(connected: true, covers: false);
      addTearDown(app.dispose);
      meta = (await tester.runAsync(() => app.library.add(readingBook(), name: 'book.epub')))!;
      await tester.runAsync(app.syncer.sync);
      await tester.pumpWidget(app.widget);
      // Starting runs a sync, as every start of the app does.
      app.syncer.start();
      await app.until(tester, () => app.remote.lists == 2 && !app.syncer.running);
      app.remote.sent.clear();
      app.library.saveState(meta.hash, const Position(0, 7), 0.2);
    }

    testWidgets('sends the place that has not been sent yet, at once', (tester) async {
      await startReading(tester);
      expect(app.remote.sent, isEmpty);
      final lists = app.remote.lists;
      const leaving = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
      leaving.forEach(tester.binding.handleAppLifecycleStateChanged);
      await app.until(tester, () => app.remote.sent.isNotEmpty);
      expect(app.remote.sent, ['state/${meta.hash}.json']);
      expect(app.remote.lists, lists, reason: 'only the place is sent, without asking what the storage has');
      leaving.reversed.forEach(tester.binding.handleAppLifecycleStateChanged);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    testWidgets('by closing its window waits for that place to be sent', (tester) async {
      await startReading(tester);
      var closed = false;
      unawaited(tester.binding.handleRequestAppExit().then((_) => closed = true));
      await tester.pump();
      expect(closed, isFalse);
      await app.until(tester, () => closed);
      expect(app.remote.sent, ['state/${meta.hash}.json']);
    });

    testWidgets('by closing its window does not wait long for a storage that does not answer', (tester) async {
      await startReading(tester);
      app.remote.hold = Completer<void>();
      var closed = false;
      unawaited(tester.binding.handleRequestAppExit().then((_) => closed = true));
      await app.until(tester, () => app.remote.waiting > 0);
      expect(closed, isFalse);
      await tester.pump(const Duration(seconds: 3));
      expect(closed, isTrue);
      app.remote.hold!.complete();
    });
  });

  group('removing a book on a device that syncs', () {
    testWidgets('asks first, since it removes it from the other device too', (tester) async {
      useScreen(tester, desktop);
      final app = TestApp.create(connected: true, covers: false);
      addTearDown(app.dispose);
      final meta = (await tester.runAsync(() => app.library.add(readingBook(), name: 'book.epub')))!;
      await tester.pumpWidget(app.widget);
      final cover = find.byKey(ValueKey(meta.hash));

      Future<void> askToRemove() async {
        await tester.tap(cover, buttons: kSecondaryButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Remove'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }

      await askToRemove();
      expect(find.text('Remove “A Book to Read” from this device and the other one?'), findsOneWidget);
      await tester.tap(find.text('Keep'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(cover, findsOneWidget);

      await askToRemove();
      await tester.tap(find.text('Remove').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(cover, findsNothing);
      expect(app.library.removed.single.hash, meta.hash);
      // The sync that sends the removal on starts a moment later.
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
