import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../app/paths.dart';
import '../book/book_files.dart';
import '../book/model.dart';
import '../book/open_book.dart';
import '../epub/epub_parser.dart';
import 'cover_colour.dart';
import 'covers.dart' as covers;

/// What the library knows about a book without opening it.
class BookMeta {
  const BookMeta({
    required this.hash,
    required this.title,
    this.author,
    required this.format,
    required this.size,
    required this.added,
    this.removed,
  });

  factory BookMeta.fromJson(Map<String, dynamic> json) {
    return BookMeta(
      hash: json['hash'] as String,
      title: json['title'] as String,
      author: json['author'] as String?,
      format: json['format'] as String,
      size: json['size'] as int,
      added: DateTime.parse(json['added'] as String),
      removed: json['removed'] == null ? null : DateTime.parse(json['removed'] as String),
    );
  }

  /// The SHA-256 of the book's file. Both devices know a book by it.
  final String hash;
  final String title;
  final String? author;

  /// "epub" or "pdf".
  final String format;
  final int size;
  final DateTime added;

  /// When the book was taken out of the library, if it was. Its details stay
  /// behind with this set, so that the other device learns of it and does
  /// not bring the book back.
  final DateTime? removed;

  /// When this was last true: the time of removal, or of adding.
  DateTime get changed => removed ?? added;

  Map<String, Object?> toJson() => {
    'hash': hash,
    'title': title,
    if (author != null) 'author': author,
    'format': format,
    'size': size,
    'added': added.toUtc().toIso8601String(),
    if (removed != null) 'removed': removed!.toUtc().toIso8601String(),
  };
}

/// Where a book was left, and when.
class ReadingState {
  const ReadingState({required this.position, required this.progress, required this.updated, required this.device});

  factory ReadingState.fromJson(Map<String, dynamic> json) {
    return ReadingState(
      position: Position.fromJson(json['position'] as Map<String, dynamic>),
      progress: (json['progress'] as num).toDouble(),
      updated: DateTime.parse(json['updated'] as String),
      device: json['device'] as String? ?? '',
    );
  }

  final Position position;

  /// From 0 to 1.
  final double progress;
  final DateTime updated;

  /// The device the book was last read on.
  final String device;

  Map<String, Object?> toJson() => {
    'position': position.toJson(),
    'progress': progress,
    'updated': updated.toUtc().toIso8601String(),
    'device': device,
  };
}

/// Makes the picture of a book's cover. Returns whether there is a new one.
typedef CoverMaker = Future<bool> Function(AppPaths paths, BookMeta meta);

/// The books this device knows of and where each was left. A book that the
/// other device has added is known here before its file has come over.
class Library extends ChangeNotifier {
  Library(this.paths, {this._makeCover = covers.makeCover, String? device})
    : device = device ?? (Platform.isAndroid ? 'phone' : 'desktop') {
    _read();
  }

  final AppPaths paths;

  /// What this device is called in the places it saves.
  final String device;
  final CoverMaker _makeCover;
  final _books = <String, BookMeta>{};
  final _removed = <String, BookMeta>{};
  final _states = <String, ReadingState>{};
  final _here = <String>{};
  final _previous = <String, ReadingState>{};
  final _colours = <String, int>{};
  Future<void> _colouring = Future.value();
  final _arrivals = StreamController<String>.broadcast(sync: true);
  final _edits = StreamController<String>.broadcast(sync: true);
  Future<void> _preparing = Future.value();
  final _parsing = <String, Future<String?>>{};

  /// The books, the one read most recently first.
  List<BookMeta> get books {
    DateTime last(BookMeta book) => _states[book.hash]?.updated ?? book.added;
    return _books.values.toList()..sort((a, b) => last(b).compareTo(last(a)));
  }

  /// The book that was read last, if any has been read at all.
  BookMeta? get current {
    BookMeta? latest;
    for (final book in _books.values) {
      final read = _states[book.hash]?.updated;
      if (read != null && (latest == null || read.isAfter(_states[latest.hash]!.updated))) latest = book;
    }
    return latest;
  }

  /// The books that were taken out of the library, here or on the other
  /// device. Only their details are left.
  Iterable<BookMeta> get removed => _removed.values;

  ReadingState? stateOf(String hash) => _states[hash];

  /// The fingerprints of books whose place has just arrived from the other
  /// device. A reader that has such a book open goes there.
  Stream<String> get arrivals => _arrivals.stream;

  /// The names of the files this device has just changed by itself: the
  /// details of a book added or removed, the place of one read on. They are
  /// what a sync has to send.
  Stream<String> get edits => _edits.stream;

  /// Whether the book's file is on this device.
  bool isHere(BookMeta book) => _here.contains(book.hash);

  /// The picture of the book's cover. It may not exist: not yet, or never.
  File coverOf(String hash) => paths.coverFile(hash);

  /// The colour the book's cover has most of, if that is known and the
  /// cover has one. See [colourOfCover].
  int? colourOf(String hash) => _colours[hash];

  /// Reads everything from disk.
  void _read() {
    for (final file in paths.meta.listSync().whereType<File>()) {
      try {
        final meta = BookMeta.fromJson(jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
        (meta.removed == null ? _books : _removed)[meta.hash] = meta;
      } on Object {
        // A file that is not a book's details is left alone.
      }
    }
    for (final hash in _books.keys) {
      final state = _stateOnDisk(hash);
      if (state != null) _states[hash] = state;
    }
    for (final file in paths.books.listSync().whereType<File>()) {
      final name = p.basename(file.path);
      // A file still arriving has more after its ending.
      if (name.endsWith('.epub') || name.endsWith('.pdf')) _here.add(p.basenameWithoutExtension(name));
    }
    try {
      final json = jsonDecode(paths.colours.readAsStringSync()) as Map<String, dynamic>;
      for (final entry in json.entries) {
        _colours[entry.key] = entry.value as int;
      }
    } on Object {
      // Found again from the covers, as they are needed.
    }
    try {
      final json = jsonDecode(paths.previous.readAsStringSync()) as Map<String, dynamic>;
      for (final entry in json.entries) {
        _previous[entry.key] = ReadingState.fromJson(entry.value as Map<String, dynamic>);
      }
    } on Object {
      // Nothing to go back to, as on most days.
    }
  }

  ReadingState? _stateOnDisk(String hash) {
    try {
      return ReadingState.fromJson(jsonDecode(paths.stateFile(hash).readAsStringSync()) as Map<String, dynamic>);
    } on Object {
      // Not opened yet.
      return null;
    }
  }

  /// Reads again what is kept about these books, after a sync has changed
  /// it: a book the other device added, removed or read on.
  void refresh(Iterable<String> hashes) {
    final arrived = <String>[];
    for (final hash in hashes.toSet()) {
      final BookMeta meta;
      try {
        meta = BookMeta.fromJson(jsonDecode(paths.metaFile(hash).readAsStringSync()) as Map<String, dynamic>);
      } on Object {
        continue;
      }
      if (meta.hash != hash) continue;
      if (meta.removed != null) {
        if (_books.remove(hash) != null) _drop(meta);
        _removed[hash] = meta;
        continue;
      }
      _removed.remove(hash);
      _books[hash] = meta;
      final state = _stateOnDisk(hash);
      final was = _states[hash];
      if (state == null || state.updated == was?.updated) continue;
      _states[hash] = state;
      if (state.device == device) continue;
      // The place this device had is kept, once, for going back to.
      if (was != null && was.position != state.position && !_previous.containsKey(hash)) {
        _previous[hash] = was;
        _writePrevious();
      }
      arrived.add(hash);
    }
    notifyListeners();
    arrived.forEach(_arrivals.add);
  }

  /// Says that a book's file or its cover has come over from the other
  /// device. A book that has come is made ready for reading: an EPUB is
  /// taken apart, and a cover is made if none came.
  void arrived(String hash) {
    final meta = _books[hash];
    _colour(hash);
    if (meta != null && !_here.contains(hash) && paths.bookFile(hash, meta.format).existsSync()) {
      _here.add(hash);
      // One book after another: many may come at once.
      _preparing = _preparing
          .then((_) async {
            if (meta.format == 'epub') await _parsed(meta);
            await _cover(meta);
          })
          .catchError((Object _) {});
    }
    notifyListeners();
  }

  /// Where this device had the book before a place from the other device
  /// took over, if that has happened since it was last asked: asking
  /// forgets it.
  ReadingState? takePrevious(String hash) {
    final was = _previous.remove(hash);
    if (was != null) _writePrevious();
    return was;
  }

  void _writePrevious() {
    if (_previous.isEmpty) {
      if (paths.previous.existsSync()) insist(paths.previous.deleteSync);
    } else {
      writeWhole(paths.previous, jsonEncode({for (final entry in _previous.entries) entry.key: entry.value.toJson()}));
    }
  }

  /// Makes the cover of every book that has none yet, one after another,
  /// and finds the colour of every cover whose colour is not known.
  Future<void> makeMissingCovers() async {
    for (final book in books) {
      if (isHere(book) && !paths.coverFile(book.hash).existsSync()) await _cover(book);
    }
    for (final book in books) {
      _colour(book.hash);
    }
  }

  /// Finds the colour of a book's cover, unless it is known. One cover at a
  /// time: a library new to the phone may have many to look at.
  void _colour(String hash) {
    if (_colours.containsKey(hash)) return;
    _colouring = _colouring.then((_) async {
      final cover = paths.coverFile(hash);
      if (_colours.containsKey(hash) || !_books.containsKey(hash) || !cover.existsSync()) return;
      _colours[hash] = await colourOfCover(cover);
      if (!_books.containsKey(hash)) return;
      try {
        writeWhole(paths.colours, jsonEncode(_colours));
      } on FileSystemException {
        // Found again the next time.
      }
      notifyListeners();
    });
  }

  Future<void> _cover(BookMeta meta) async {
    final made = await _makeCover(paths, meta);
    if (!made) return;
    if (_books.containsKey(meta.hash)) {
      notifyListeners();
      _colour(meta.hash);
    } else {
      // The book was removed while its cover was being made.
      final cover = paths.coverFile(meta.hash);
      if (cover.existsSync()) insist(cover.deleteSync);
    }
  }

  /// Takes a book out of the library, with everything kept about it. Its
  /// details stay, marked as removed, for the other device to learn of it.
  void remove(String hash) {
    final meta = _books.remove(hash);
    if (meta == null) return;
    final gone = BookMeta.fromJson({...meta.toJson(), 'removed': DateTime.now().toUtc().toIso8601String()});
    _removed[hash] = gone;
    writeWhole(paths.metaFile(hash), jsonEncode(gone.toJson()));
    _drop(gone);
    notifyListeners();
    _edits.add('meta/$hash.json');
  }

  /// Deletes everything about a removed book but its details.
  void _drop(BookMeta meta) {
    final hash = meta.hash;
    _states.remove(hash);
    _here.remove(hash);
    _colours.remove(hash);
    if (_previous.remove(hash) != null) _writePrevious();
    final files = [
      paths.bookFile(hash, meta.format),
      paths.stateFile(hash),
      paths.coverFile(hash),
      paths.translationFile(hash),
    ];
    for (final file in files) {
      if (file.existsSync()) _delete(file);
    }
    final parsed = paths.parsedFolder(hash);
    if (parsed.existsSync()) _delete(parsed);
  }

  /// Deletes what is left of a removed book. On Windows another program may
  /// have it open; then it stays behind, and the book is gone all the same.
  void _delete(FileSystemEntity left) {
    try {
      insist(() => left.deleteSync(recursive: true));
    } on FileSystemException {
      if (!Platform.isWindows) rethrow;
    }
  }

  /// Adds the book in [bytes], named [name] where it came from. Adding a book
  /// that is already here returns the one that is here.
  ///
  /// Throws [BookFormatException] if the file cannot be read as a book.
  Future<BookMeta> add(Uint8List bytes, {required String name}) async {
    final root = paths.root.path;
    return _added(await Isolate.run(() => _import(bytes, root, name)));
  }

  /// Adds the book in the file at [path], like [add]. A large PDF is never
  /// held in memory this way: it is read through once and copied.
  Future<BookMeta> addFile(String path) async {
    final root = paths.root.path;
    return _added(await Isolate.run(() => _importFile(path, root)));
  }

  BookMeta _added(Object result) {
    if (result is String) throw BookFormatException(result);
    final meta = BookMeta.fromJson(result as Map<String, dynamic>);
    final isNew = !_books.containsKey(meta.hash);
    // A book known from the other device may get its file this way first.
    final cameNow = _here.add(meta.hash);
    _books[meta.hash] = meta;
    _removed.remove(meta.hash);
    notifyListeners();
    if (cameNow) unawaited(_cover(meta));
    if (isNew) _edits.add('meta/${meta.hash}.json');
    return meta;
  }

  /// Opens an EPUB for reading, parsing it again first if its parsed form is
  /// missing or was made by an older version of Alice. A PDF needs no opening:
  /// it is read straight from its file.
  Future<OpenBook> open(BookMeta meta) async {
    final folder = paths.parsedFolder(meta.hash);
    var book = OpenBook.open(folder);
    if (book == null) {
      final error = await _parsed(meta);
      if (error != null) throw BookFormatException(error);
      book = OpenBook.open(folder)!;
    }
    return book;
  }

  /// Takes an EPUB apart unless that has been done. Asked twice for the same
  /// book at once, it does so once: a book that has just come may be opened
  /// while it is still being made ready.
  Future<String?> _parsed(BookMeta meta) {
    return _parsing[meta.hash] ??= _parse(paths, meta).whenComplete(() {
      _parsing.remove(meta.hash);
    });
  }

  void saveState(String hash, Position position, double progress) {
    final state = ReadingState(position: position, progress: progress, updated: DateTime.now(), device: device);
    _states[hash] = state;
    writeWhole(paths.stateFile(hash), jsonEncode(state.toJson()));
    notifyListeners();
    _edits.add('state/$hash.json');
  }
}

/// Takes an EPUB apart into Alice's own form, in a background isolate, unless
/// that has been done. Returns a message for the reader if it cannot be.
Future<String?> _parse(AppPaths paths, BookMeta meta) {
  final folder = paths.parsedFolder(meta.hash);
  final source = paths.bookFile(meta.hash, meta.format).path;
  final title = meta.title;
  return Isolate.run(() {
    if (readBookIndex(folder) != null) return null;
    try {
      writeParsedBook(folder, parseEpub(File(source).readAsBytesSync(), fallbackTitle: title));
      return null;
    } on BookFormatException catch (error) {
      return error.message;
    }
  });
}

/// Whether a file that starts with these bytes is a PDF.
bool isPdf(List<int> start) {
  const mark = [0x25, 0x50, 0x44, 0x46, 0x2D]; // %PDF-
  // The mark may come after a few stray bytes.
  for (var at = 0; at + mark.length <= start.length && at < 1024; at++) {
    var found = true;
    for (var i = 0; i < mark.length && found; i++) {
      found = start[at + i] == mark[i];
    }
    if (found) return true;
  }
  return false;
}

/// The title and the author that a file's name suggests. A PDF is named after
/// its file, and books are often kept as "Author - Title.pdf", or come from a
/// download site as "Title (Author) (Z-Library).pdf".
({String title, String? author}) namesFrom(String fileName) {
  var name = p.basenameWithoutExtension(fileName).replaceAll('_', ' ');
  // Brackets with nothing in them say nothing.
  name = name.replaceAll(RegExp(r'\(\s*\)|\[\s*\]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final tagged = RegExp(r'\s*\((z-library|z-lib\.org)\)$', caseSensitive: false);
  if (tagged.hasMatch(name)) {
    name = name.replaceFirst(tagged, '');
    final writer = RegExp(r'^(.+?)\s*\(([^()]+)\)$').firstMatch(name);
    if (writer != null) return (title: writer.group(1)!, author: writer.group(2)!.trim());
  }
  final dash = name.indexOf(' - ');
  if (dash > 0) {
    final first = name.substring(0, dash).trim();
    final rest = name.substring(dash + 3).trim();
    final looksLikeAName = first.split(' ').length <= 5 && !first.contains(RegExp(r'\d'));
    if (looksLikeAName && rest.isNotEmpty) return (title: rest, author: first);
  }
  return (title: name.isEmpty ? 'Untitled' : name, author: null);
}

/// Runs in a background isolate. Returns the new book's details as JSON, or
/// a message for the reader if the file is not a book Alice can open.
///
/// A book whose details are here already keeps them: they may have come from
/// the other device ahead of the file. A book that was removed is added
/// afresh.
Object _import(Uint8List bytes, String root, String name) {
  final paths = AppPaths(Directory(root));
  final hash = sha256.convert(bytes).toString();
  final known = _known(paths, hash);
  if (isPdf(bytes)) {
    final file = paths.bookFile(hash, 'pdf');
    if (known == null) return _keepPdf(paths, hash, name, bytes.length, (file) => file.writeAsBytesSync(bytes));
    if (!file.existsSync()) file.writeAsBytesSync(bytes);
    return known;
  }
  final file = paths.bookFile(hash, 'epub');
  if (known != null && file.existsSync() && readBookIndex(paths.parsedFolder(hash)) != null) return known;
  final ParsedBook book;
  try {
    book = parseEpub(bytes, fallbackTitle: p.basenameWithoutExtension(name));
  } on BookFormatException catch (error) {
    return error.message;
  }
  writeParsedBook(paths.parsedFolder(hash), book);
  file.writeAsBytesSync(bytes);
  if (known != null) return known;
  final meta = BookMeta(
    hash: hash,
    title: book.index.title,
    author: book.index.author,
    format: 'epub',
    size: bytes.length,
    added: DateTime.now(),
  );
  paths.metaFile(hash).writeAsStringSync(jsonEncode(meta.toJson()));
  return meta.toJson();
}

/// Like [_import], from a file. Also runs in a background isolate.
Object _importFile(String path, String root) {
  final file = File(path);
  if (!file.existsSync()) return 'This file is gone.';
  final reader = file.openSync();
  try {
    if (!isPdf(reader.readSync(1024))) return _import(file.readAsBytesSync(), root, path);
    // Read through once for its fingerprint, a piece at a time.
    reader.setPositionSync(0);
    final digest = AccumulatorSink<Digest>();
    final input = sha256.startChunkedConversion(digest);
    while (true) {
      final piece = reader.readSync(1 << 20);
      if (piece.isEmpty) break;
      input.add(piece);
    }
    input.close();
    final paths = AppPaths(Directory(root));
    final hash = digest.events.single.toString();
    final known = _known(paths, hash);
    if (known == null) return _keepPdf(paths, hash, path, file.lengthSync(), (to) => file.copySync(to.path));
    final kept = paths.bookFile(hash, 'pdf');
    if (!kept.existsSync()) file.copySync(kept.path);
    return known;
  } finally {
    reader.closeSync();
  }
}

/// The details of a book that is in the library already, or null. Its file
/// may not be here yet.
Map<String, dynamic>? _known(AppPaths paths, String hash) {
  final file = paths.metaFile(hash);
  if (!file.existsSync()) return null;
  try {
    final meta = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    return meta['removed'] == null ? meta : null;
  } on Object {
    return null;
  }
}

Map<String, Object?> _keepPdf(AppPaths paths, String hash, String name, int size, void Function(File to) store) {
  store(paths.bookFile(hash, 'pdf'));
  final names = namesFrom(name);
  final meta = BookMeta(
    hash: hash,
    title: names.title,
    author: names.author,
    format: 'pdf',
    size: size,
    added: DateTime.now(),
  );
  paths.metaFile(hash).writeAsStringSync(jsonEncode(meta.toJson()));
  return meta.toJson();
}
