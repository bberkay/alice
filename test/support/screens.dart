import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/app/paths.dart';
import 'package:leaf/app/settings.dart';
import 'package:leaf/library/library.dart';
import 'package:leaf/main.dart';
import 'package:material_ui/material_ui.dart';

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

/// The app with its own library in a temporary folder.
class TestApp {
  TestApp._(this.folder, this.paths, this.settings, this.library);

  final translator = FakeTranslator();

  factory TestApp.create() {
    final folder = Directory.systemTemp.createTempSync('leaf-screens-');
    final paths = AppPaths(folder)..create();
    return TestApp._(folder, paths, Settings(paths.settings), Library(paths));
  }

  final Directory folder;
  final AppPaths paths;
  final Settings settings;
  final Library library;
  final _boundary = GlobalKey();

  Widget get widget => RepaintBoundary(
    key: _boundary,
    child: LeafApp(library: library, settings: settings, translator: translator),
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

  void dispose() => folder.deleteSync(recursive: true);
}
