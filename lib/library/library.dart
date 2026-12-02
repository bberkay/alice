import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../app/paths.dart';
import '../book/book_files.dart';
import '../book/model.dart';
import '../book/open_book.dart';
import '../epub/epub_parser.dart';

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

/// The books on this device and where each was left.
class Library extends ChangeNotifier {
  Library(this.paths) {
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
  final _books = <String, BookMeta>{};
  final _states = <String, ReadingState>{};

  static String get deviceName => Platform.isAndroid ? 'phone' : 'desktop';

  /// The books, the one read most recently first.
  List<BookMeta> get books {
    DateTime last(BookMeta book) => _states[book.hash]?.updated ?? book.added;
    return _books.values.toList()..sort((a, b) => last(b).compareTo(last(a)));
  }

  ReadingState? stateOf(String hash) => _states[hash];

  /// Adds the book in [bytes], named [name] where it came from. Adding a book
  /// that is already here returns the one that is here.
  ///
  /// Throws [BookFormatException] if the file cannot be read as a book.
  Future<BookMeta> add(Uint8List bytes, {required String name}) async {
    final root = paths.root.path;
    final result = await Isolate.run(() => _import(bytes, root, name));
    if (result is String) throw BookFormatException(result);
    final meta = BookMeta.fromJson(result as Map<String, dynamic>);
    _books[meta.hash] = meta;
    notifyListeners();
    return meta;
  }

  /// Opens a book for reading, parsing it again first if its parsed form is
  /// missing or was made by an older version of Leaf.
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
    paths.stateFile(hash).writeAsString(jsonEncode(state.toJson()));
    notifyListeners();
  }
}

/// Runs in a background isolate. Returns the new book's details as JSON, or
/// a message for the reader if the file is not a book Leaf can open.
Object _import(Uint8List bytes, String root, String name) {
  final paths = AppPaths(Directory(root));
  final hash = sha256.convert(bytes).toString();
  final metaFile = paths.metaFile(hash);
  if (metaFile.existsSync() && readBookIndex(paths.parsedFolder(hash)) != null) {
    return jsonDecode(metaFile.readAsStringSync()) as Map<String, dynamic>;
  }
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
  metaFile.writeAsStringSync(jsonEncode(meta.toJson()));
  return meta.toJson();
}
