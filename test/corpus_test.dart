// Runs the parser over the owner's own books, which are never kept in the
// repository. Skipped on a machine that does not have them.
//
//   flutter test test/corpus_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:alice/book/model.dart';
import 'package:alice/epub/epub_parser.dart';

void main() {
  final folder = Directory('${Platform.environment['HOME']}/Books');
  final books = folder.existsSync()
      ? (folder.listSync().whereType<File>().where((file) => file.path.toLowerCase().endsWith('.epub')).toList()
          ..sort((a, b) => a.path.compareTo(b.path)))
      : <File>[];

  test('every EPUB in ~/Books parses into a sound book', skip: books.isEmpty ? 'no books here' : false, () {
    for (final file in books) {
      final name = file.uri.pathSegments.last;
      final watch = Stopwatch()..start();
      final book = parseEpub(file.readAsBytesSync());
      final elapsed = watch.elapsedMilliseconds;

      var links = 0, notes = 0, broken = 0, images = 0, styled = 0;
      final kinds = <String, int>{};
      for (final chapter in book.chapters) {
        for (final block in chapter.blocks) {
          if (block is ImageBlock) {
            images++;
            expect(book.images, contains(block.file), reason: name);
            expect(block.width, greaterThan(0), reason: name);
          }
          if (block is! TextBlock) continue;
          kinds[block.kind.name] = (kinds[block.kind.name] ?? 0) + 1;
          expect(block.spans, isNotEmpty, reason: name);
          expect(block.text.trim(), isNotEmpty, reason: name);
          for (final span in block.spans) {
            if (span.style & (SpanStyle.italic | SpanStyle.bold) != 0) styled++;
            final link = span.link;
            if (link == null || link.contains(':')) continue;
            links++;
            if (span.has(SpanStyle.noteRef)) notes++;
            final hash = link.indexOf('#');
            final chapterNumber = int.parse(hash < 0 ? link : link.substring(0, hash));
            expect(chapterNumber, inInclusiveRange(0, book.chapters.length - 1), reason: name);
            if (hash >= 0 && !book.chapters[chapterNumber].anchors.containsKey(link.substring(hash + 1))) broken++;
          }
        }
        for (final anchor in chapter.anchors.values) {
          expect(
            anchor.block,
            inInclusiveRange(0, chapter.blocks.isEmpty ? 0 : chapter.blocks.length - 1),
            reason: name,
          );
        }
      }
      for (final entry in book.index.toc) {
        expect(entry.chapter, inInclusiveRange(0, book.chapters.length - 1), reason: name);
        expect(entry.block, lessThan(book.chapters[entry.chapter].blocks.length.clamp(1, 1 << 30)), reason: name);
      }
      expect(broken, lessThanOrEqualTo(links ~/ 100), reason: '$name has links that lead nowhere');
      expect(book.index.length, greaterThan(50000), reason: name);
      expect(book.index.toc, isNotEmpty, reason: name);
      expect(book.index.cover, isNotNull, reason: name);

      // ignore: avoid_print
      print(
        '${name.length > 34 ? name.substring(0, 34) : name.padRight(34)} ${elapsed.toString().padLeft(4)} ms  '
        '"${book.index.title}" by ${book.index.author}  chapters ${book.chapters.length}  '
        'blocks ${book.index.blockCount}  chars ${book.index.length}  toc ${book.index.toc.length}  images $images  '
        'emphasised spans $styled  links $links (notes $notes, broken $broken)  $kinds',
      );
    }
  });
}
