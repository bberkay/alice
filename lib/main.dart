import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'app/diagnostics.dart';
import 'app/paths.dart';
import 'app/settings.dart';
import 'app/theme.dart';
import 'library/library.dart';
import 'library/library_screen.dart';
import 'sync/syncer.dart';
import 'translate/translator.dart';

/// Starts Feather. On the desktop a book's path can be given to add and open it.
Future<void> main(List<String> arguments) async {
  Diagnostics.start();
  final paths = await AppPaths.find();
  final settings = Settings(paths.settings);
  // LEAF_DEVICE gives this device another name, for trying sync out with two
  // libraries on one machine.
  final library = Library(paths, device: Platform.environment['LEAF_DEVICE']);
  final syncer = Syncer(library);
  final app = LeafApp(
    library: library,
    settings: settings,
    translator: GoogleTranslator(),
    syncer: syncer,
    openAtStart: arguments.firstOrNull,
  );
  final diagnostics = Diagnostics.instance;
  diagnostics?.importInbox((path) async => (await library.addFile(path)).title);
  diagnostics?.sync = syncer.sync;
  runApp(diagnostics == null ? app : RepaintBoundary(key: diagnostics.boundary, child: app));
  // Once the library is on screen: nothing may hold that up.
  WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) => syncer.start());
}

class LeafApp extends StatelessWidget {
  const LeafApp({
    super.key,
    required this.library,
    required this.settings,
    required this.translator,
    required this.syncer,
    this.bold = false,
    this.openAtStart,
  });

  final Library library;
  final Settings settings;
  final Translator translator;
  final Syncer syncer;

  /// Which strength of the design the app wears, while there are two.
  final bool bold;
  final String? openAtStart;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, child) => MaterialApp(
        title: 'Feather',
        debugShowCheckedModeBanner: false,
        // Light and dark swap at once: fading would set every line anew for
        // each frame of the fade.
        themeAnimationDuration: Duration.zero,
        // The percentage in the bar says where the reader is; a scrollbar on
        // a list that only knows the blocks near the screen would not.
        scrollBehavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
        theme: leafTheme(Brightness.light, bold: bold),
        darkTheme: leafTheme(Brightness.dark, bold: bold),
        themeMode: switch (settings.theme) {
          ThemeChoice.system => ThemeMode.system,
          ThemeChoice.light => ThemeMode.light,
          ThemeChoice.dark => ThemeMode.dark,
        },
        home: LibraryScreen(
          library: library,
          settings: settings,
          translator: translator,
          syncer: syncer,
          openAtStart: openAtStart,
        ),
      ),
    );
  }
}
