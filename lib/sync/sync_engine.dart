import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../app/paths.dart';
import 'remote.dart';

/// Makes this device's files and the storage the same, so that the other
/// device, which does likewise, ends up with the same books at the same
/// places.
///
/// Nothing is queued: each run compares what is here with what is there and
/// with what both were after the last run, and settles every difference.
/// What was changed without a connection is simply still different the next
/// time.
///
/// - **Details and places** are small files. One changed on one side only is
///   copied to the other. One changed on both is decided by the times
///   written in it: the place read last wins, and so does a removal or an
///   adding, whichever came last.
/// - **Books and covers** never change once made. One that is on one side
///   only is copied to the other.
/// - **A removed book** leaves its details behind, marked. Everything else
///   about it is deleted, here and there.
/// - Nothing here is ever deleted because the storage lacks it: an emptied
///   bucket is filled again, not obeyed.
///
/// It works on files alone and waits for none of them in a way that would
/// hold up a frame, but it is meant to run away from the screen all the
/// same: see [runApart].
class SyncEngine {
  SyncEngine(this.paths, this.remote, {this.moveBooks = true, void Function(String name)? onChange})
    : _onChange = onChange ?? ((_) {});

  final AppPaths paths;
  final Remote remote;

  /// Whether whole books may be sent and fetched in this run. Not over a
  /// connection that costs by the megabyte.
  final bool moveBooks;

  /// Called with the name of every file this has put on the device or
  /// changed there, such as "state/" and a fingerprint and ".json".
  final void Function(String name) _onChange;

  /// For every small file, the mark it had here and there after the last
  /// run that dealt with it.
  final _records = <String, ({String? here, String? there})>{};

  static final _small = RegExp(r'^(meta|state)/[0-9a-f]{64}\.json$');

  File _file(String name) => File('${paths.root.path}/$name');
  static String _hashOf(String name) => p.basename(name).split('.').first;
  static String _markOf(List<int> bytes) => md5.convert(bytes).toString();

  /// Asks the storage for something small, to see whether it answers.
  Future<void> tryOut() => remote.list('meta/');

  /// One whole run. Throws [RemoteFailure] if the storage could not be used;
  /// what was settled before that stays settled.
  Future<void> run() async {
    await _readRecords();
    try {
      _clearUp();
      final there = {for (final file in await remote.list('')) file.name: file};

      // Which books there are, first: everything else depends on it.
      await _severally(await _names('meta', there), (name) => _settle(name, there));
      final books = await _books();
      final live = [
        for (final book in books)
          if (!book.removed) book,
      ]..sort((a, b) => a.size.compareTo(b.size));

      // Nothing stays of a book that was removed, there or here.
      for (final gone in books.where((book) => book.removed)) {
        for (final name in [gone.file, 'covers/${gone.hash}.png', 'state/${gone.hash}.json']) {
          if (there.remove(name) != null) await remote.delete(name);
          _records.remove(name);
          final file = _file(name);
          if (file.existsSync()) insist(file.deleteSync);
        }
        final translations = paths.translationFile(gone.hash);
        if (translations.existsSync()) insist(translations.deleteSync);
        final parsed = paths.parsedFolder(gone.hash);
        if (parsed.existsSync()) insist(() => parsed.deleteSync(recursive: true));
      }

      // Where each book was left.
      final hashes = {for (final book in live) book.hash};
      final places = (await _names('state', there)).where((name) => hashes.contains(_hashOf(name)));
      await _severally(places, (name) => _settle(name, there));

      // The covers, and then the books themselves, the small ones first. One
      // that the storage will not take or give does not keep the others back.
      RemoteFailure? refused;
      Future<void> each(Future<void> Function() move) async {
        try {
          await move();
        } on RemoteFailure catch (failure) {
          if (failure.offline) rethrow;
          refused ??= failure;
        }
      }

      await _severally(live, (book) async {
        final name = 'covers/${book.hash}.png';
        final cover = _file(name);
        final here = cover.existsSync();
        if (here && !there.containsKey(name)) {
          await each(() async => remote.write(name, await cover.readAsBytes()));
        } else if (!here && there.containsKey(name)) {
          await each(() async {
            final bytes = await remote.read(name);
            if (bytes == null) return;
            _write(cover, bytes);
            _onChange(name);
          });
        }
      });
      if (moveBooks) {
        for (final book in live) {
          final file = _file(book.file);
          final here = file.existsSync();
          if (here && !there.containsKey(book.file)) {
            await each(() => remote.send(file, book.file, sha256: book.hash));
          } else if (!here && there.containsKey(book.file)) {
            await each(() => fetchBook(book.hash, book.format));
          }
        }
      }
      if (refused != null) throw refused!;
    } finally {
      await _writeRecords();
    }
  }

  /// Sends where one book is now and nothing else, without looking at what
  /// the storage has: the reader is in the book, so no place is newer.
  Future<void> sendPlace(String hash) async {
    await _readRecords();
    final name = 'state/$hash.json';
    final mine = await _read(_file(name));
    if (mine == null) return;
    final mark = _markOf(mine);
    if (_records[name]?.here == mark) return;
    await _send(name, mine, mark);
    await _writeRecords();
  }

  /// Brings a book's file here. It is the book only once all of it has come
  /// and it is what its fingerprint says.
  Future<void> fetchBook(String hash, String format) async {
    final name = 'books/$hash.$format';
    final file = _file(name);
    if (file.existsSync()) return;
    final arriving = File('${file.path}.${Random().nextInt(1 << 32).toRadixString(36)}.part');
    try {
      await remote.fetch(name, arriving);
      final found = (await sha256.bind(arriving.openRead()).first).toString();
      if (found != hash) throw const RemoteFailure('A book arrived damaged');
      insist(() => arriving.renameSync(file.path));
    } finally {
      if (arriving.existsSync()) insist(arriving.deleteSync);
    }
    _onChange(name);
  }

  /// Does [work] for each of [items], a few of them at a time. The storage
  /// takes up to a second over a small file that is new to it, and no longer
  /// over several at once.
  static Future<void> _severally<T>(Iterable<T> items, Future<void> Function(T item) work) async {
    final left = items.iterator;
    Future<void> one() async {
      while (left.moveNext()) {
        await work(left.current);
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) one()]);
  }

  /// Deletes what an interrupted fetch left behind. One that is still under
  /// way, for a book the reader asked for, is not that old.
  void _clearUp() {
    final old = DateTime.now().subtract(const Duration(hours: 1));
    for (final file in paths.books.listSync().whereType<File>()) {
      if (file.path.endsWith('.part') && file.lastModifiedSync().isBefore(old)) file.deleteSync();
    }
  }

  /// The books this device knows of, after their details have been settled.
  Future<List<_Book>> _books() async {
    final books = <_Book>[];
    await for (final entry in paths.meta.list()) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      try {
        final json = jsonDecode(await entry.readAsString()) as Map<String, dynamic>;
        final book = (
          hash: json['hash'] as String,
          format: json['format'] as String,
          size: json['size'] as int,
          removed: json['removed'] != null,
        );
        final real = book.hash == _hashOf(entry.path) && (book.format == 'epub' || book.format == 'pdf');
        if (real) books.add(book);
      } on Object {
        // Not a book's details.
      }
    }
    return books;
  }

  /// The small files of [folder] that are here, are there, or were at the
  /// last run.
  Future<List<String>> _names(String folder, Map<String, RemoteFile> there) async {
    final names = <String>{
      await for (final entry in Directory('${paths.root.path}/$folder').list())
        if (entry is File) '$folder/${p.basename(entry.path)}',
      ...there.keys.where((name) => name.startsWith('$folder/')),
      ..._records.keys.where((name) => name.startsWith('$folder/')),
    };
    return names.where(_small.hasMatch).toList()..sort();
  }

  /// Makes one small file the same here and there.
  Future<void> _settle(String name, Map<String, RemoteFile> there) async {
    final file = _file(name);
    final mine = await _read(file);
    final myMark = mine == null ? null : _markOf(mine);
    final theirMark = there[name]?.mark;
    final record = _records[name];
    final iChanged = myMark != record?.here;
    final theyChanged = theirMark != record?.there;

    if (mine == null && theirMark == null) {
      _records.remove(name);
    } else if (!iChanged && !theyChanged) {
      return;
    } else if (theirMark == null) {
      // Never there, or gone from there: what is here goes up.
      await _send(name, mine!, myMark!);
    } else if (mine == null) {
      await _take(name, file, null, theirMark);
    } else if (!theyChanged) {
      await _send(name, mine, myMark!);
    } else if (myMark == theirMark) {
      // Changed on both sides, to the same thing.
      _records[name] = (here: myMark, there: theirMark);
    } else if (!iChanged) {
      await _take(name, file, mine, theirMark);
    } else {
      final theirs = await remote.read(name);
      if (theirs == null || _newer(mine, theirs)) {
        await _send(name, mine, myMark!);
      } else {
        await _keep(name, file, mine, theirs, theirMark);
      }
    }
  }

  Future<void> _send(String name, List<int> bytes, String mark) async {
    _records[name] = (here: mark, there: await remote.write(name, bytes));
  }

  Future<void> _take(String name, File file, List<int>? mine, String theirMark) async {
    final theirs = await remote.read(name);
    // Gone since it was listed: the next run sees to it.
    if (theirs == null) return;
    if (_timeIn(theirs, name) == null) {
      // What the storage has cannot be read. What is here, if anything, can.
      if (mine != null) await _send(name, mine, _markOf(mine));
    } else {
      await _keep(name, file, mine, theirs, theirMark);
    }
  }

  /// Puts what the storage has in the file's place, unless the file was
  /// changed while that was being fetched: then the next run decides.
  Future<void> _keep(String name, File file, List<int>? mine, List<int> theirs, String theirMark) async {
    final now = await _read(file);
    if ((now == null ? null : _markOf(now)) != (mine == null ? null : _markOf(mine))) return;
    _write(file, theirs);
    _records[name] = (here: _markOf(theirs), there: theirMark);
    _onChange(name);
  }

  static Future<List<int>?> _read(File file) async {
    try {
      return await file.readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  static void _write(File file, List<int> bytes) {
    final fresh = File('${file.path}.new')..writeAsBytesSync(bytes);
    insist(() => fresh.renameSync(file.path));
  }

  /// The time a small file speaks of: when the place was left, or when the
  /// book was removed or added. Null if it is not such a file, or not the
  /// one its name says.
  static DateTime? _timeIn(List<int> bytes, String name) {
    try {
      final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (name.startsWith('meta/') && json['hash'] != _hashOf(name)) return null;
      return DateTime.parse((json['updated'] ?? json['removed'] ?? json['added']) as String);
    } on Object {
      return null;
    }
  }

  /// Whether the file here says something later than the one there. A file
  /// that cannot be read loses to one that can.
  static bool _newer(List<int> mine, List<int> theirs) {
    final here = _timeIn(mine, '');
    final there = _timeIn(theirs, '');
    if (here == null || there == null) return there == null && here != null;
    return here.isAfter(there);
  }

  Future<void> _readRecords() async {
    _records.clear();
    try {
      final json = jsonDecode(await paths.syncRecords.readAsString()) as Map<String, dynamic>;
      for (final entry in (json['files'] as Map<String, dynamic>).entries) {
        final marks = entry.value as List<dynamic>;
        _records[entry.key] = (here: marks[0] as String?, there: marks[1] as String?);
      }
    } on Object {
      // Never synced, or a record that cannot be read: everything is
      // compared afresh.
    }
  }

  Future<void> _writeRecords() async {
    try {
      writeWhole(
        paths.syncRecords,
        jsonEncode({
          'files': {
            for (final entry in _records.entries) entry.key: [entry.value.here, entry.value.there],
          },
        }),
      );
    } on FileSystemException {
      // The next run compares afresh.
    }
  }
}

/// What a run needs to know of a book.
typedef _Book = ({String hash, String format, int size, bool removed});

extension on _Book {
  String get file => 'books/$hash.$format';
}
