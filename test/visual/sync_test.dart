// Pictures of what syncing adds to the screens, on the phone: the settings
// page in its two states, a book that has not come over yet among those
// that have, and the offer to go back after following the other device.
// Saved to the folder named by ALICE_SHOTS, and skipped without it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/paths.dart';
import 'package:alice/app/settings.dart';
import 'package:alice/book/model.dart';
import 'package:alice/library/library.dart';
import 'package:alice/sync/sync_engine.dart';
import 'package:material_ui/material_ui.dart';

import '../support/book_fixture.dart';
import '../support/epub_fixture.dart';
import '../support/fake_remote.dart';
import '../support/screens.dart';

void main() {
  final shots = Platform.environment['ALICE_SHOTS'];
  final skip = shots == null;

  setUpAll(loadAppFonts);

  for (final dark in [false, true]) {
    final tone = dark ? '-dark' : '';

    testWidgets('phone: the page for syncing$tone', skip: skip, (tester) async {
      useScreen(tester, phone);
      final app = TestApp.create();
      addTearDown(app.dispose);
      if (dark) app.settings.theme = ThemeChoice.dark;
      await tester.pumpWidget(app.widget);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump();
      await app.shoot(tester, '$shots/sync-alone$tone.png');
    });

    testWidgets('phone: the page for syncing, with the code$tone', skip: skip, (tester) async {
      useScreen(tester, phone);
      final app = TestApp.create(connected: true);
      addTearDown(app.dispose);
      if (dark) app.settings.theme = ThemeChoice.dark;
      await tester.pumpWidget(app.widget);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump();
      await tester.tap(find.text('Sync now'));
      await app.until(tester, () => app.syncer.lastSynced != null);
      await tester.ensureVisible(find.text('Show the code'));
      await tester.pump();
      await tester.tap(find.text('Show the code'));
      await tester.pump();
      await app.shoot(tester, '$shots/sync-code$tone.png');
    });

    testWidgets('phone: a book that has not come over yet, and following$tone', skip: skip, (tester) async {
      useScreen(tester, phone);
      // The other device has three books, one of them with a place.
      final remote = FakeRemote();
      final folder = Directory.systemTemp.createTempSync('alice-other-');
      addTearDown(() => folder.deleteSync(recursive: true));
      late BookMeta read;
      await tester.runAsync(() async {
        final other = Library(AppPaths(folder)..create(), device: 'desktop', makeCover: TestApp.noCover);
        read = await other.add(readingBook(), name: 'book.epub');
        for (final title in ['Walden', 'A Room of One’s Own']) {
          await other.add(
            buildEpub(title: title, author: 'Somebody', chapters: {'a.xhtml': xhtml('<p>$title</p>')}),
            name: '$title.epub',
          );
        }
        await SyncEngine(other.paths, remote).run();
      });
      // This one has the first of them, read to another place, and is on mobile data.
      final app = TestApp.create(connected: true, metered: true, remote: remote, device: 'phone', covers: false);
      addTearDown(app.dispose);
      if (dark) app.settings.theme = ThemeChoice.dark;
      await tester.runAsync(() => app.library.add(readingBook(), name: 'book.epub'));
      app.library.saveState(read.hash, const Position(0, 5), 0.1);
      await tester.runAsync(app.syncer.sync);
      await tester.pumpWidget(app.widget);
      await app.settle(tester);
      await app.shoot(tester, '$shots/sync-library$tone.png');

      final state = ReadingState(
        position: const Position(1, 20),
        progress: 0.5,
        updated: DateTime.now().add(const Duration(seconds: 1)),
        device: 'desktop',
      );
      app.paths.stateFile(read.hash).writeAsStringSync(jsonEncode(state.toJson()));
      app.library.refresh([read.hash]);
      await tester.tap(find.byKey(ValueKey(read.hash)));
      await app.settle(tester);
      await app.settle(tester);
      await app.shoot(tester, '$shots/sync-followed$tone.png');
      // The place sent on its way out must not outlive the test.
      await tester.pump(const Duration(seconds: 30));
    });
  }
}
