import 'dart:convert';
import 'dart:io';

import '../app/paths.dart';
import 'translator.dart';

/// The translations already made for one book, kept in a file so that the
/// same selection is answered at once the next time, also without a
/// connection.
class TranslationCache {
  TranslationCache(this._file);

  final File _file;
  Map<String, Translation>? _known;

  Map<String, Translation> get _all {
    final known = _known;
    if (known != null) return known;
    final read = <String, Translation>{};
    try {
      final json = jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>;
      for (final entry in json.entries) {
        read[entry.key] = Translation.fromJson(entry.value as Map<String, dynamic>);
      }
    } on Object {
      // No translations yet, or a file that cannot be read: start afresh.
    }
    return _known = read;
  }

  Translation? get(String text) => _all[text];

  void put(String text, Translation translation) {
    _all[text] = translation;
    try {
      _file.parent.createSync(recursive: true);
      writeWhole(_file, jsonEncode({for (final entry in _all.entries) entry.key: entry.value.toJson()}));
    } on FileSystemException {
      // It is still known for as long as the book is open.
    }
  }
}
