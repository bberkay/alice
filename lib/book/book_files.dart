/// Reading and writing a parsed book on disk.
///
/// A parsed book is a folder: index.json, one file per chapter, and the
/// images. Chapters are separate files so that a book opens by reading only
/// the chapter it was left in.
library;

import 'dart:convert';
import 'dart:io';

import '../app/paths.dart';
import '../epub/epub_parser.dart';
import 'model.dart';

/// Writes [book] into [folder], replacing whatever was there.
void writeParsedBook(Directory folder, ParsedBook book) {
  // Written beside the final place and moved in, so a half-written book is
  // never mistaken for a whole one.
  final work = Directory('${folder.path}.new');
  if (work.existsSync()) insist(() => work.deleteSync(recursive: true));
  Directory('${work.path}/chapters').createSync(recursive: true);
  for (var number = 0; number < book.chapters.length; number++) {
    File('${work.path}/chapters/$number.json').writeAsStringSync(jsonEncode(book.chapters[number].toJson()));
  }
  for (final image in book.images.entries) {
    final file = File('${work.path}/${image.key}');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(image.value);
  }
  File('${work.path}/index.json').writeAsStringSync(jsonEncode(book.index.toJson()));
  if (folder.existsSync()) insist(() => folder.deleteSync(recursive: true));
  insist(() => work.renameSync(folder.path));
}

/// The index of the parsed book in [folder], or null if there is none that
/// this version of Alice can read.
BookIndex? readBookIndex(Directory folder) {
  try {
    final json = jsonDecode(File('${folder.path}/index.json').readAsStringSync()) as Map<String, dynamic>;
    if (json['version'] != BookIndex.version) return null;
    return BookIndex.fromJson(json);
  } on Object {
    return null;
  }
}

Chapter readChapter(Directory folder, int number) {
  final text = File('${folder.path}/chapters/$number.json').readAsStringSync();
  return Chapter.fromJson(jsonDecode(text) as Map<String, dynamic>);
}
