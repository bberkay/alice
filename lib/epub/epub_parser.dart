/// Reads an EPUB file into Feather's own form: chapters of blocks, a table of
/// contents and the images.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../book/model.dart';
import 'chapter_builder.dart';
import 'image_size.dart';
import 'style_hints.dart';

/// A book as it comes out of the parser, before it is written to disk.
class ParsedBook {
  ParsedBook(this.index, this.chapters, this.images);

  final BookIndex index;
  final List<Chapter> chapters;

  /// Image files by their path inside the parsed book's folder.
  final Map<String, Uint8List> images;
}

/// The file cannot be read as a book. [message] is fit to show to the reader.
class BookFormatException implements Exception {
  BookFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

ParsedBook parseEpub(Uint8List bytes, {String? fallbackTitle}) => _EpubParser(bytes).parse(fallbackTitle);

class _ManifestItem {
  _ManifestItem(this.path, this.mediaType, this.properties);

  final String path;
  final String mediaType;
  final String properties;
}

class _EpubParser {
  _EpubParser(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } on Object {
      throw BookFormatException('This file is not an EPUB.');
    }
    for (final file in archive.files) {
      if (!file.isFile) continue;
      _files[file.name] = file;
      _filesIgnoringCase[file.name.toLowerCase()] = file;
    }
  }

  final _files = <String, ArchiveFile>{};
  final _filesIgnoringCase = <String, ArchiveFile>{};
  final _images = <String, Uint8List>{};
  final _imageBlocks = <String, ImageBlock?>{};
  final _chapterOf = <String, int>{};

  static final _scheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:');
  static final _whitespace = RegExp(r'\s+');
  static final _noteText = RegExp(r'^[\[(]?\d{1,4}[\])]?$|^[*†‡§¶]{1,3}$');
  static final _selfClosing = RegExp(r'<([a-zA-Z][\w:.-]*)((?:\s[^<>]*?)?)\s*/>');
  static const _voidTags = {
    'area',
    'base',
    'br',
    'col',
    'embed',
    'hr',
    'img',
    'input',
    'link',
    'meta',
    'param',
    'source',
    'track',
    'wbr',
  };

  ParsedBook parse(String? fallbackTitle) {
    final containerText = _textOrNull('META-INF/container.xml');
    if (containerText == null) throw BookFormatException('This file is not an EPUB.');
    final String opfPath;
    final XmlDocument opf;
    try {
      final container = XmlDocument.parse(containerText);
      opfPath = _decode(
        container.descendantElements.firstWhere((e) => e.localName == 'rootfile').getAttribute('full-path')!,
      );
      opf = XmlDocument.parse(_text(opfPath));
    } on BookFormatException {
      rethrow;
    } on Object {
      throw BookFormatException('This EPUB is damaged: its list of contents cannot be read.');
    }
    _refuseIfProtected();

    final base = p.posix.dirname(opfPath);
    final manifest = <String, _ManifestItem>{};
    for (final item in opf.descendantElements.where((e) => e.localName == 'item')) {
      final id = item.getAttribute('id');
      final href = item.getAttribute('href');
      if (id == null || href == null) continue;
      manifest[id] = _ManifestItem(
        _join(base, href),
        item.getAttribute('media-type') ?? '',
        item.getAttribute('properties') ?? '',
      );
    }

    final spine = <String>[];
    for (final reference in opf.descendantElements.where((e) => e.localName == 'itemref')) {
      final item = manifest[reference.getAttribute('idref')];
      if (item != null && !_chapterOf.containsKey(item.path)) {
        _chapterOf[item.path] = spine.length;
        spine.add(item.path);
      }
    }
    if (spine.isEmpty) throw BookFormatException('This EPUB has no chapters.');

    final css = StringBuffer();
    for (final item in manifest.values) {
      if (item.mediaType == 'text/css' || item.path.toLowerCase().endsWith('.css')) {
        css.writeln(_textOrNull(item.path) ?? '');
      }
    }
    final hints = StyleHints.parse(css.toString());

    var chapters = <Chapter>[];
    for (final path in spine) {
      final source = _textOrNull(path);
      if (source == null) {
        chapters.add(Chapter([], {}));
        continue;
      }
      final builder = ChapterBuilder(
        hints: hints,
        resolveLink: (href) => _resolveLink(path, href),
        resolveImage: (source, alt) => _image(p.posix.dirname(path), source, alt),
      );
      chapters.add(builder.build(_parseHtml(source).body!));
    }
    chapters = _finishSpans(chapters);
    if (chapters.every((chapter) => chapter.blocks.isEmpty)) throw BookFormatException('This EPUB has nothing in it.');

    String? metadata(String name) {
      for (final element in opf.descendantElements) {
        if (element.localName == name && element.parentElement?.localName == 'metadata') {
          final text = element.innerText.replaceAll(_whitespace, ' ').trim();
          if (text.isNotEmpty) return text;
        }
      }
      return null;
    }

    final authors = [
      for (final element in opf.descendantElements)
        if (element.localName == 'creator' && element.innerText.trim().isNotEmpty)
          element.innerText.replaceAll(_whitespace, ' ').trim(),
    ];

    final index = BookIndex(
      title: metadata('title') ?? fallbackTitle ?? 'Untitled',
      author: authors.isEmpty ? null : authors.join(', '),
      language: metadata('language'),
      cover: _cover(opf, manifest, chapters),
      chapters: [for (final chapter in chapters) (blocks: chapter.blocks.length, length: chapter.length)],
      toc: _toc(opf, manifest, chapters),
    );
    return ParsedBook(index, chapters, _images);
  }

  /// Books with copy protection have their text scrambled. Scrambled fonts
  /// alone are harmless, since Feather does not use a book's fonts.
  void _refuseIfProtected() {
    final encryption = _textOrNull('META-INF/encryption.xml');
    if (encryption == null) return;
    final protected = RegExp(r'URI="([^"]+)"').allMatches(encryption).any((match) {
      final path = match.group(1)!.toLowerCase();
      return path.endsWith('.xhtml') || path.endsWith('.html') || path.endsWith('.htm');
    });
    if (protected) throw BookFormatException('This book is copy-protected and cannot be opened.');
  }

  // Files and paths.

  ArchiveFile? _file(String path) => _files[path] ?? _filesIgnoringCase[path.toLowerCase()];

  String? _textOrNull(String path) {
    final file = _file(path);
    if (file == null) return null;
    final text = utf8.decode(file.content, allowMalformed: true);
    return text.startsWith('﻿') ? text.substring(1) : text;
  }

  String _text(String path) =>
      _textOrNull(path) ?? (throw BookFormatException('This EPUB is damaged: $path is missing.'));

  static String _decode(String href) {
    try {
      return Uri.decodeFull(href);
    } on Object {
      return href;
    }
  }

  /// The path from the book's root of [href] as written in a file in [folder].
  static String _join(String folder, String href) {
    final decoded = _decode(href);
    if (decoded.startsWith('/')) return p.posix.normalize(decoded.substring(1));
    return p.posix.normalize(folder == '.' ? decoded : p.posix.join(folder, decoded));
  }

  String _resolveLink(String fromPath, String href) {
    if (_scheme.hasMatch(href) || href.startsWith('//')) return href;
    if (href.startsWith('#')) return '$fromPath$href';
    final hash = href.indexOf('#');
    final path = _join(p.posix.dirname(fromPath), hash < 0 ? href : href.substring(0, hash));
    return hash < 0 ? path : '$path${href.substring(hash)}';
  }

  /// XHTML may close any element with "/>", which the HTML parser only
  /// understands for elements that never have content.
  dom.Document _parseHtml(String source) {
    final fixed = source.replaceAllMapped(_selfClosing, (match) {
      final tag = match.group(1)!;
      if (_voidTags.contains(tag.toLowerCase())) return match.group(0)!;
      return '<$tag${match.group(2)}></$tag>';
    });
    return html.parse(fixed);
  }

  // Images.

  ImageBlock? _image(String folder, String source, String? alt) {
    if (_scheme.hasMatch(source)) return null;
    final hash = source.indexOf('#');
    final path = _join(folder, hash < 0 ? source : source.substring(0, hash));
    final known = _imageBlocks[path];
    if (known != null || _imageBlocks.containsKey(path)) {
      return known == null ? null : ImageBlock(known.file, width: known.width, height: known.height, alt: alt);
    }
    final bytes = _file(path)?.content;
    final info = bytes == null ? null : readImageInfo(bytes);
    // Spacers and other one-pixel tricks are not pictures.
    if (bytes == null || info == null || info.width < 4 || info.height < 4) {
      _imageBlocks[path] = null;
      return null;
    }
    final file = 'images/${_images.length}.${info.extension}';
    _images[file] = bytes;
    final block = ImageBlock(file, width: info.width, height: info.height, alt: alt);
    _imageBlocks[path] = block;
    return block;
  }

  String? _cover(XmlDocument opf, Map<String, _ManifestItem> manifest, List<Chapter> chapters) {
    _ManifestItem? item;
    for (final candidate in manifest.values) {
      if (candidate.properties.split(' ').contains('cover-image')) item = candidate;
    }
    if (item == null) {
      for (final meta in opf.descendantElements.where((e) => e.localName == 'meta')) {
        if (meta.getAttribute('name') == 'cover') item = manifest[meta.getAttribute('content')];
      }
    }
    if (item != null) {
      final block = _image('.', Uri.encodeFull(item.path), null);
      if (block != null) return block.file;
    }
    // Otherwise the first picture near the front is nearly always the cover.
    for (final chapter in chapters.take(3)) {
      for (final block in chapter.blocks) {
        if (block is ImageBlock) return block.file;
      }
    }
    return null;
  }

  // Links and styles, once every chapter is known.

  /// Points links at chapters instead of files, marks links to notes, and
  /// drops a style that covers most of the book, where it is the publisher's
  /// base style and not emphasis.
  List<Chapter> _finishSpans(List<Chapter> chapters) {
    var total = 0;
    final styled = <int, int>{SpanStyle.small: 0, SpanStyle.italic: 0, SpanStyle.bold: 0};
    for (final chapter in chapters) {
      for (final block in chapter.blocks) {
        if (block is! TextBlock) continue;
        for (final span in block.spans) {
          total += span.text.length;
          for (final bit in styled.keys) {
            if (span.has(bit)) styled[bit] = styled[bit]! + span.text.length;
          }
        }
      }
    }
    var dropped = 0;
    if (total > 0) {
      if (styled[SpanStyle.small]! > total * 0.3) dropped |= SpanStyle.small;
      if (styled[SpanStyle.italic]! > total * 0.6) dropped |= SpanStyle.italic;
      if (styled[SpanStyle.bold]! > total * 0.6) dropped |= SpanStyle.bold;
    }

    Span finish(Span span) {
      var style = span.style & ~dropped;
      var link = span.link;
      if (link != null && !_scheme.hasMatch(link) && !link.startsWith('//')) {
        final hash = link.indexOf('#');
        final chapter = _chapterOf[hash < 0 ? link : link.substring(0, hash)];
        if (chapter == null) {
          link = null;
          style &= ~SpanStyle.noteRef;
        } else {
          link = hash < 0 ? '$chapter' : '$chapter${link.substring(hash)}';
          if (span.has(SpanStyle.superscript) || _noteText.hasMatch(span.text.trim())) style |= SpanStyle.noteRef;
        }
      }
      if (style == span.style && link == span.link) return span;
      return Span(span.text, style: style, link: link);
    }

    // Dropping a link or a style can leave neighbours that are now alike.
    List<Span> merged(List<Span> spans) {
      final result = <Span>[];
      for (final span in spans.map(finish)) {
        final last = result.isEmpty ? null : result.last;
        if (last != null && last.style == span.style && last.link == span.link) {
          result.last = Span(last.text + span.text, style: span.style, link: span.link);
        } else {
          result.add(span);
        }
      }
      return result;
    }

    return [
      for (final chapter in chapters)
        Chapter([
          for (final block in chapter.blocks)
            if (block is TextBlock)
              TextBlock(
                merged(block.spans),
                kind: block.kind,
                level: block.level,
                alignment: block.alignment,
                indent: block.indent,
                marker: block.marker,
              )
            else
              block,
        ], chapter.anchors),
    ];
  }

  // Table of contents.

  List<TocEntry> _toc(XmlDocument opf, Map<String, _ManifestItem> manifest, List<Chapter> chapters) {
    TocEntry? entry(String title, int depth, String target) {
      final hash = target.indexOf('#');
      final chapter = _chapterOf[hash < 0 ? target : target.substring(0, hash)];
      final clean = title.replaceAll(_whitespace, ' ').trim();
      if (chapter == null || clean.isEmpty) return null;
      final anchor = hash < 0 ? null : chapters[chapter].anchors[target.substring(hash + 1)];
      return TocEntry(clean, depth, chapter, anchor?.block ?? 0);
    }

    final entries = <TocEntry>[];
    for (final document in manifest.values) {
      if (!document.properties.split(' ').contains('nav')) continue;
      final source = _textOrNull(document.path);
      if (source == null) continue;
      final navs = _parseHtml(source).querySelectorAll('nav');
      if (navs.isEmpty) continue;
      final nav = navs.firstWhere(
        (nav) => nav.attributes.values.any((value) => value.split(' ').contains('toc')),
        orElse: () => navs.first,
      );

      void list(dom.Element parent, int depth) {
        for (final item in parent.children.where((child) => child.localName == 'li')) {
          final label = item.children.where((child) => child.localName == 'a' || child.localName == 'span').firstOrNull;
          final href = label?.attributes['href'];
          if (label != null && href != null) {
            final found = entry(label.text, depth, _resolveLink(document.path, href));
            if (found != null) entries.add(found);
          }
          for (final nested in item.children.where((child) => child.localName == 'ol')) {
            list(nested, depth + 1);
          }
        }
      }

      final top = nav.children.where((child) => child.localName == 'ol').firstOrNull;
      if (top != null) list(top, 0);
      if (entries.isNotEmpty) return entries;
    }

    for (final item in manifest.values) {
      if (item.mediaType != 'application/x-dtbncx+xml' && !item.path.toLowerCase().endsWith('.ncx')) continue;
      final source = _textOrNull(item.path);
      if (source == null) continue;
      final XmlDocument ncx;
      try {
        ncx = XmlDocument.parse(source);
      } on Object {
        continue;
      }
      void points(XmlElement parent, int depth) {
        for (final point in parent.childElements.where((e) => e.localName == 'navPoint')) {
          final label = point.childElements.where((e) => e.localName == 'navLabel').firstOrNull?.innerText ?? '';
          final src = point.childElements.where((e) => e.localName == 'content').firstOrNull?.getAttribute('src');
          if (src != null) {
            final found = entry(label, depth, _resolveLink(item.path, src));
            if (found != null) entries.add(found);
          }
          points(point, depth + 1);
        }
      }

      final map = ncx.descendantElements.where((e) => e.localName == 'navMap').firstOrNull;
      if (map != null) points(map, 0);
      if (entries.isNotEmpty) return entries;
    }
    return entries;
  }
}
