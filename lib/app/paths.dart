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

/// Where Feather keeps its files. The layout of books, meta and state is the same
/// as in the cloud bucket, so syncing is a comparison of files.
class AppPaths {
  AppPaths(this.root, {this._connection});

  /// Finds the data folder. LEAF_DATA overrides it, for trying things out
  /// without touching the real library.
  static Future<AppPaths> find() async {
    final override = Platform.environment['LEAF_DATA'];
    if (override != null && override.isNotEmpty) return AppPaths(Directory(override))..create();
    File? connection;
    if (Platform.isLinux) {
      // On the desktop the connection is where settings are looked for.
      final home = Platform.environment['HOME'];
      final named = Platform.environment['XDG_CONFIG_HOME'];
      final config = named != null && named.isNotEmpty ? named : (home == null ? null : '$home/.config');
      if (config != null) connection = File('$config/leaf/b2.json');
    }
    return AppPaths(await getApplicationSupportDirectory(), connection: connection)..create();
  }

  final Directory root;
  final File? _connection;

  Directory get books => Directory('${root.path}/books');
  Directory get meta => Directory('${root.path}/meta');
  Directory get state => Directory('${root.path}/state');

  /// Small pictures of the books' covers, for the library.
  Directory get covers => Directory('${root.path}/covers');

  /// Books in Feather's own form, made from the files in [books]. Not synced.
  Directory get parsed => Directory('${root.path}/parsed');

  /// What has been translated before, for each book. Not synced.
  Directory get translations => Directory('${root.path}/translations');
  File get settings => File('${root.path}/settings.json');

  /// What opens the storage the books are kept in besides this device. It
  /// never leaves the device except as a setup code the reader asks for.
  File get connection => _connection ?? File('${root.path}/connection.json');

  /// What every synced file looked like, here and in the storage, after the
  /// last sync, and when the last sync that went through was.
  File get syncRecords => File('${root.path}/sync.json');
  File get synced => File('${root.path}/synced.txt');

  /// The colour each book's cover has most of. Worked out here, not synced.
  File get colours => File('${root.path}/colours.json');

  /// Where books were on this device before a place from the other device
  /// took over, for the reader to go back to.
  File get previous => File('${root.path}/previous.json');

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
