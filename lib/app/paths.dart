import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Writes [text] to [file] at once and whole: the text goes to a new file,
/// which then takes the old one's place. A file written this way is never
/// found half written, and of two writes the later one always wins.
void writeWhole(File file, String text) {
  File('${file.path}.new')
    ..writeAsStringSync(text)
    ..renameSync(file.path);
}

/// Where Leaf keeps its files. The layout of books, meta and state is the same
/// as in the cloud bucket, so syncing is a comparison of files.
class AppPaths {
  AppPaths(this.root);

  /// Finds the data folder. LEAF_DATA overrides it, for trying things out
  /// without touching the real library.
  static Future<AppPaths> find() async {
    final override = Platform.environment['LEAF_DATA'];
    final root = override != null && override.isNotEmpty ? Directory(override) : await getApplicationSupportDirectory();
    return AppPaths(root)..create();
  }

  final Directory root;

  Directory get books => Directory('${root.path}/books');
  Directory get meta => Directory('${root.path}/meta');
  Directory get state => Directory('${root.path}/state');

  /// Small pictures of the books' covers, for the library.
  Directory get covers => Directory('${root.path}/covers');

  /// Books in Leaf's own form, made from the files in [books]. Not synced.
  Directory get parsed => Directory('${root.path}/parsed');

  /// What has been translated before, for each book. Not synced.
  Directory get translations => Directory('${root.path}/translations');
  File get settings => File('${root.path}/settings.json');

  File bookFile(String hash, String format) => File('${books.path}/$hash.$format');
  File metaFile(String hash) => File('${meta.path}/$hash.json');
  File stateFile(String hash) => File('${state.path}/$hash.json');
  File coverFile(String hash) => File('${covers.path}/$hash.png');
  File translationFile(String hash) => File('${translations.path}/$hash.json');
  Directory parsedFolder(String hash) => Directory('${parsed.path}/$hash');

  void create() {
    for (final folder in [books, meta, state, covers, parsed]) {
      folder.createSync(recursive: true);
    }
  }
}
