import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Does [change], which renames or deletes a file or a folder, and tells what
/// it gave.
///
/// Windows refuses that while anything has the file open, such as the sync
/// reading it or a virus scanner looking at what was just written. Neither
/// takes long, so there it is tried again for up to a fifth of a second.
T insist<T>(T Function() change, {bool? onWindows}) {
  if (!(onWindows ?? Platform.isWindows)) return change();
  // Access denied, in use by another process, partly locked, and a folder
  // whose last file is still on its way out.
  const passing = {5, 32, 33, 145};
  for (var tries = 1; ; tries++) {
    try {
      return change();
    } on FileSystemException catch (error) {
      if (tries == 20 || !passing.contains(error.osError?.errorCode)) rethrow;
      sleep(const Duration(milliseconds: 10));
    }
  }
}

/// Writes [text] to [file] at once and whole: the text goes to a new file,
/// which then takes the old one's place. A file written this way is never
/// found half written, and of two writes the later one always wins.
void writeWhole(File file, String text) {
  final fresh = File('${file.path}.new')..writeAsStringSync(text);
  insist(() => fresh.renameSync(file.path));
}

/// Where Alice keeps its files. The layout of books, meta and state is the same
/// as in the cloud bucket, so syncing is a comparison of files.
class AppPaths {
  AppPaths(this.root, {this._connection});

  /// Finds the data folder. ALICE_DATA overrides it, for trying things out
  /// without touching the real library.
  static Future<AppPaths> find() async {
    final override = Platform.environment['ALICE_DATA'];
    if (override != null && override.isNotEmpty) return AppPaths(Directory(override))..create();
    if (Platform.isLinux) {
      // On the desktop the library is where data is looked for, and the
      // connection where settings are: ~/.local/share/alice, ~/.config/alice.
      final home = Platform.environment['HOME'];
      String? folder(String variable, String otherwise) {
        final named = Platform.environment[variable];
        return named != null && named.isNotEmpty ? named : (home == null ? null : '$home/$otherwise');
      }

      final data = folder('XDG_DATA_HOME', '.local/share');
      final config = folder('XDG_CONFIG_HOME', '.config');
      if (data != null) {
        return AppPaths(Directory('$data/alice'), connection: config == null ? null : File('$config/alice/b2.json'))
          ..create();
      }
    }
    if (Platform.isWindows) {
      // Not in the roaming folder, which some workplaces copy over the network
      // at every sign-in: the library may be large.
      final data = Platform.environment['LOCALAPPDATA'];
      if (data != null && data.isNotEmpty) {
        return AppPaths(Directory('$data\\Alice'), connection: File('$data\\Alice\\b2.json'))..create();
      }
    }
    return AppPaths(await getApplicationSupportDirectory())..create();
  }

  final Directory root;
  final File? _connection;

  Directory get books => Directory('${root.path}/books');
  Directory get meta => Directory('${root.path}/meta');
  Directory get state => Directory('${root.path}/state');

  /// Small pictures of the books' covers, for the library.
  Directory get covers => Directory('${root.path}/covers');

  /// Books in Alice's own form, made from the files in [books]. Not synced.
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
