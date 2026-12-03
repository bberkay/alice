import 'package:material_ui/material_ui.dart';

import 'app/diagnostics.dart';
import 'app/paths.dart';
import 'app/settings.dart';
import 'app/theme.dart';
import 'library/library.dart';
import 'library/library_screen.dart';
import 'translate/translator.dart';

/// Starts Leaf. On the desktop a book's path can be given to add and open it.
Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  Diagnostics.start();
  final paths = await AppPaths.find();
  final settings = Settings(paths.settings);
  final library = Library(paths);
  final app = LeafApp(
    library: library,
    settings: settings,
    translator: GoogleTranslator(),
    openAtStart: arguments.firstOrNull,
  );
  final diagnostics = Diagnostics.instance;
  diagnostics?.importInbox((path) async => (await library.addFile(path)).title);
  runApp(diagnostics == null ? app : RepaintBoundary(key: diagnostics.boundary, child: app));
}

class LeafApp extends StatelessWidget {
  const LeafApp({super.key, required this.library, required this.settings, required this.translator, this.openAtStart});

  final Library library;
  final Settings settings;
  final Translator translator;
  final String? openAtStart;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, child) => MaterialApp(
        title: 'Leaf',
        debugShowCheckedModeBanner: false,
        // Light and dark swap at once: fading would set every line anew for
        // each frame of the fade.
        themeAnimationDuration: Duration.zero,
        // The percentage in the bar says where the reader is; a scrollbar on
        // a list that only knows the blocks near the screen would not.
        scrollBehavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
        theme: leafTheme(Brightness.light),
        darkTheme: leafTheme(Brightness.dark),
        themeMode: switch (settings.theme) {
          ThemeChoice.system => ThemeMode.system,
          ThemeChoice.light => ThemeMode.light,
          ThemeChoice.dark => ThemeMode.dark,
        },
        home: LibraryScreen(library: library, settings: settings, translator: translator, openAtStart: openAtStart),
      ),
    );
  }
}
