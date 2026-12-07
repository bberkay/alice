// Shows what the parser makes of an EPUB.
//
//   dart run tool/inspect_epub.dart book.epub              a summary
//   dart run tool/inspect_epub.dart book.epub --broken     links whose target is missing
//   dart run tool/inspect_epub.dart book.epub --chapter 3  the blocks of one chapter
//   dart run tool/inspect_epub.dart book.epub --toc        the table of contents
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:alice/book/model.dart';
import 'package:alice/epub/epub_parser.dart';

void main(List<String> arguments) {
  if (arguments.isEmpty) {
    stderr.writeln('usage: dart run tool/inspect_epub.dart <file.epub> [--broken | --toc | --chapter <n>]');
    exit(64);
  }
  final book = parseEpub(File(arguments.first).readAsBytesSync());
  final index = book.index;
  if (arguments.contains('--toc')) {
    for (final entry in index.toc) {
      print('${'  ' * entry.depth}${entry.title}  ->  chapter ${entry.chapter}, block ${entry.block}');
    }
    return;
  }
  if (arguments.contains('--chapter')) {
    final number = int.parse(arguments[arguments.indexOf('--chapter') + 1]);
    final chapter = book.chapters[number];
    for (var i = 0; i < chapter.blocks.length; i++) {
      final block = chapter.blocks[i];
      switch (block) {
        case TextBlock():
          final details = [
            block.kind.name,
            if (block.level > 0) 'h${block.level}',
            if (block.alignment != TextAlignment.start) block.alignment.name,
            if (block.indent > 0) 'indent ${block.indent}',
            if (block.marker != null) 'marker ${block.marker}',
          ].join(', ');
          final text = block.spans.map((span) {
            final marks = [if (span.style != 0) span.style, if (span.link != null) '->${span.link}'].join(' ');
            return marks.isEmpty ? span.text : '[${span.text}|$marks]';
          }).join();
          print('$i ($details) $text');
        case ImageBlock():
          print('$i (image ${block.width}x${block.height}) ${block.file} ${block.alt ?? ''}');
        case RuleBlock():
          print('$i (rule)');
      }
    }
    print('anchors: ${chapter.anchors}');
    return;
  }
  if (arguments.contains('--broken')) {
    for (var c = 0; c < book.chapters.length; c++) {
      for (final block in book.chapters[c].blocks.whereType<TextBlock>()) {
        for (final span in block.spans) {
          final link = span.link;
          if (link == null || link.contains(':')) continue;
          final hash = link.indexOf('#');
          if (hash < 0) continue;
          final target = int.parse(link.substring(0, hash));
          if (!book.chapters[target].anchors.containsKey(link.substring(hash + 1))) {
            print('chapter $c: "${span.text}" -> $link');
          }
        }
      }
    }
    return;
  }
  print('${index.title} by ${index.author} (${index.language})');
  print('${book.chapters.length} chapters, ${index.blockCount} blocks, ${index.length} characters');
  print('${index.toc.length} entries in the table of contents, ${book.images.length} images, cover ${index.cover}');
  for (var c = 0; c < book.chapters.length; c++) {
    final first = book.chapters[c].blocks.whereType<TextBlock>().firstOrNull?.text ?? '';
    print(
      '  $c: ${index.chapters[c].blocks} blocks, ${index.chapters[c].length} chars  ${first.length > 60 ? first.substring(0, 60) : first}',
    );
  }
}
