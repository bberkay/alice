import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/app/paths.dart';
import 'package:leaf/app/settings.dart';
import 'package:leaf/app/theme.dart';
import 'package:leaf/library/library.dart';
import 'package:leaf/main.dart';
import 'package:leaf/sync/s3_remote.dart';
import 'package:leaf/sync/syncer.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_remote.dart';
import 'fake_translator.dart';

/// Loads the fonts the app draws with. Without this, tests draw every letter
/// as a box.
Future<void> loadAppFonts() async {
  Future<ByteData> read(String path) async => ByteData.sublistView(await File(path).readAsBytes());
  final literata = FontLoader('Literata')
    ..addFont(read('assets/fonts/Literata.ttf'))
    ..addFont(read('assets/fonts/Literata-Italic.ttf'));
  final inter = FontLoader('Inter')..addFont(read('assets/fonts/Inter.ttf'));
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      read('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'),
    );
  await Future.wait([literata.load(), inter.load(), icons.load()]);
}

const phone = (size: Size(360, 780), pixelRatio: 2.0);
const desktop = (size: Size(1280, 800), pixelRatio: 1.0);

/// Makes the test's screen the size of a device.
void useScreen(WidgetTester tester, ({Size size, double pixelRatio}) screen) {
  tester.view.devicePixelRatio = screen.pixelRatio;
  tester.view.physicalSize = screen.size * screen.pixelRatio;
  addTearDown(tester.view.reset);
}

/// The app with its own library in a temporary folder, and a storage of its
/// own in memory to sync with, if it is [connected].
class TestApp {
  TestApp._(this.folder, this.paths, this.settings, this.library, this.remote, this.syncer, this.look);

  final translator = FakeTranslator();

  factory TestApp.create({
    bool connected = false,
    bool metered = false,
    FakeRemote? remote,
    String device = 'desktop',
    bool covers = true,
    Look look = Look.paper,
  }) {
    final folder = Directory.systemTemp.createTempSync('leaf-screens-');
    final paths = AppPaths(folder)..create();
    final library = covers ? Library(paths, device: device) : Library(paths, device: device, makeCover: noCover);
    final storage = remote ?? FakeRemote();
    final syncer = Syncer(
      library,
      connection: connected ? testConnection : null,
      runner: runHere(storage),
      metered: () async => metered,
    );
    return TestApp._(folder, paths, Settings(paths.settings), library, storage, syncer, look);
  }

  static const testConnection = Connection(endpoint: 'storage.example', bucket: 'b', keyId: 'i', key: 'k');

  static Future<bool> noCover(AppPaths paths, BookMeta meta) async => false;

  final Directory folder;
  final AppPaths paths;
  final Settings settings;
  final Library library;
  final FakeRemote remote;
  final Syncer syncer;
  final Look look;
  final _boundary = GlobalKey();

  Widget get widget => RepaintBoundary(
    key: _boundary,
    child: LeafApp(library: library, settings: settings, translator: translator, syncer: syncer, look: look),
  );

  /// Lets work that happens outside the test's own clock finish: files,
  /// background isolates, image decoding.
  ///
  /// Such work comes back in steps, and each step needs a frame to carry on:
  /// a picture is read, then decoded, then drawn.
  Future<void> settle(WidgetTester tester, [Duration real = const Duration(milliseconds: 150)]) async {
    for (var step = 0; step < 5; step++) {
      await tester.runAsync(() => Future<void>.delayed(real ~/ 5));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Waits until [done] says so. A sync is many small pieces of work on files,
  /// each of which is taken up again only in a frame after it has finished.
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var step = 0; step < 600 && !done(); step++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
      await tester.pump();
    }
    expect(done(), isTrue, reason: 'waited in vain');
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Leaves the screen that is open, as the phone's back button does.
  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Saves what is on screen as a PNG.
  Future<void> shoot(WidgetTester tester, String path) async {
    final boundary = _boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: tester.view.devicePixelRatio);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File(path)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  void dispose() {
    syncer.dispose();
    folder.deleteSync(recursive: true);
  }
}
