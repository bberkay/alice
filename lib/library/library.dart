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
  });

  factory BookMeta.fromJson(Map<String, dynamic> json) {
    return BookMeta(
      hash: json['hash'] as String,
      title: json['title'] as String,
      author: json['author'] as String?,
      format: json['format'] as String,
      size: json['size'] as int,
      added: DateTime.parse(json['added'] as String),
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

  Map<String, Object?> toJson() => {
    'hash': hash,
    'title': title,
    if (author != null) 'author': author,
    'format': format,
    'size': size,
    'added': added.toUtc().toIso8601String(),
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

/// The books on this device and where each was left.
class Library extends ChangeNotifier {
  Library(this.paths, {this._makeCover = covers.makeCover}) {
    for (final file in paths.meta.listSync().whereType<File>()) {
      try {
        final meta = BookMeta.fromJson(jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
        _books[meta.hash] = meta;
      } on Object {
        // A file that is not a book's details is left alone.
      }
    }
    for (final hash in _books.keys) {
      try {
        final json = jsonDecode(paths.stateFile(hash).readAsStringSync()) as Map<String, dynamic>;
        _states[hash] = ReadingState.fromJson(json);
      } on Object {
        // Not opened yet.
      }
    }
  }

  final AppPaths paths;
  final CoverMaker _makeCover;
  final _books = <String, BookMeta>{};
  final _states = <String, ReadingState>{};

  static String get deviceName => Platform.isAndroid ? 'phone' : 'desktop';

  /// The books, the one read most recently first.
  List<BookMeta> get books {
    DateTime last(BookMeta book) => _states[book.hash]?.updated ?? book.added;
    return _books.values.toList()..sort((a, b) => last(b).compareTo(last(a)));
  }

  ReadingState? stateOf(String hash) => _states[hash];

  /// The picture of the book's cover. It may not exist: not yet, or never.
  File coverOf(String hash) => paths.coverFile(hash);

  /// Makes the cover of every book that has none yet, one after another.
  Future<void> makeMissingCovers() async {
    for (final book in books) {
      if (!paths.coverFile(book.hash).existsSync()) await _cover(book);
    }
  }

  Future<void> _cover(BookMeta meta) async {
    final made = await _makeCover(paths, meta);
    if (!made) return;
    if (_books.containsKey(meta.hash)) {
      notifyListeners();
    } else {
      // The book was removed while its cover was being made.
      final cover = paths.coverFile(meta.hash);
      if (cover.existsSync()) cover.deleteSync();
    }
  }

  /// Takes a book out of the library, with everything kept about it.
  void remove(String hash) {
    final meta = _books.remove(hash);
    if (meta == null) return;
    _states.remove(hash);
    final files = [
      paths.bookFile(hash, meta.format),
      paths.metaFile(hash),
      paths.stateFile(hash),
      paths.coverFile(hash),
      paths.translationFile(hash),
    ];
    for (final file in files) {
      if (file.existsSync()) file.deleteSync();
    }
    final parsed = paths.parsedFolder(hash);
    if (parsed.existsSync()) parsed.deleteSync(recursive: true);
    notifyListeners();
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
    _books[meta.hash] = meta;
    notifyListeners();
    if (isNew) unawaited(_cover(meta));
    return meta;
  }

  /// Opens an EPUB for reading, parsing it again first if its parsed form is
  /// missing or was made by an older version of Leaf. A PDF needs no opening:
  /// it is read straight from its file.
  Future<OpenBook> open(BookMeta meta) async {
    final folder = paths.parsedFolder(meta.hash);
    var book = OpenBook.open(folder);
    if (book == null) {
      final source = paths.bookFile(meta.hash, meta.format).path;
      final error = await Isolate.run(() {
        try {
          writeParsedBook(folder, parseEpub(File(source).readAsBytesSync(), fallbackTitle: meta.title));
          return null;
        } on BookFormatException catch (error) {
          return error.message;
        }
      });
      if (error != null) throw BookFormatException(error);
      book = OpenBook.open(folder)!;
    }
    return book;
  }

  void saveState(String hash, Position position, double progress) {
    final state = ReadingState(position: position, progress: progress, updated: DateTime.now(), device: deviceName);
    _states[hash] = state;
    writeWhole(paths.stateFile(hash), jsonEncode(state.toJson()));
    notifyListeners();
  }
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
/// a message for the reader if the file is not a book Leaf can open.
Object _import(Uint8List bytes, String root, String name) {
  final paths = AppPaths(Directory(root));
  final hash = sha256.convert(bytes).toString();
  if (isPdf(bytes)) {
    return _known(paths, hash) ?? _keepPdf(paths, hash, name, bytes.length, (file) => file.writeAsBytesSync(bytes));
  }
  final known = _known(paths, hash);
  if (known != null && readBookIndex(paths.parsedFolder(hash)) != null) return known;
  final ParsedBook book;
  try {
    book = parseEpub(bytes, fallbackTitle: p.basenameWithoutExtension(name));
  } on BookFormatException catch (error) {
    return error.message;
  }
  writeParsedBook(paths.parsedFolder(hash), book);
  paths.bookFile(hash, 'epub').writeAsBytesSync(bytes);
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
    return _known(paths, hash) ?? _keepPdf(paths, hash, path, file.lengthSync(), (to) => file.copySync(to.path));
  } finally {
    reader.closeSync();
  }
}

/// The details of a book that is here already, or null.
Map<String, dynamic>? _known(AppPaths paths, String hash) {
  final file = paths.metaFile(hash);
  if (!file.existsSync()) return null;
  final meta = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  return paths.bookFile(hash, meta['format'] as String).existsSync() ? meta : null;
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
