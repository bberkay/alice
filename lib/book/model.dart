/// What a parsed book is made of.
///
/// Pure Dart with no Flutter imports, so books can be parsed in a background
/// isolate and tested without a device.
library;

/// Style bits of a [Span].
abstract final class SpanStyle {
  static const italic = 1;
  static const bold = 2;
  static const superscript = 4;
  static const subscript = 8;
  static const small = 16;
  static const underline = 32;
  static const smallCaps = 64;
  static const code = 128;

  /// A link to a note: tapping it shows the note instead of jumping there.
  static const noteRef = 256;
}

/// A run of text with one style.
class Span {
  const Span(this.text, {this.style = 0, this.link});

  factory Span.fromJson(List<dynamic> json) {
    return Span(
      json[0] as String,
      style: json.length > 1 ? json[1] as int : 0,
      link: json.length > 2 ? json[2] as String? : null,
    );
  }

  final String text;
  final int style;

  /// Where the span leads when tapped. Inside the book this is a chapter
  /// number, optionally followed by '#' and an anchor: "12" or "12#note4".
  /// Anything else is an address outside the book.
  final String? link;

  bool has(int bit) => style & bit != 0;

  List<Object?> toJson() {
    if (link != null) return [text, style, link];
    return style == 0 ? [text] : [text, style];
  }
}

enum TextKind { paragraph, heading, listItem, tableRow, preformatted }

enum TextAlignment { start, center, end }

/// One piece of a chapter, as tall as it needs to be: a paragraph, a heading,
/// an image or a rule.
sealed class Block {
  const Block();

  factory Block.fromJson(Map<String, dynamic> json) {
    if (json.containsKey('img')) {
      return ImageBlock(
        json['img'] as String,
        width: json['w'] as int,
        height: json['h'] as int,
        alt: json['alt'] as String?,
      );
    }
    if (json.containsKey('hr')) return const RuleBlock();
    return TextBlock(
      [for (final span in json['s'] as List<dynamic>) Span.fromJson(span as List<dynamic>)],
      kind: TextKind.values[json['k'] as int? ?? 0],
      level: json['l'] as int? ?? 0,
      alignment: TextAlignment.values[json['a'] as int? ?? 0],
      indent: json['i'] as int? ?? 0,
      marker: json['m'] as String?,
    );
  }

  /// How much the block counts towards reading progress, in characters.
  int get length;

  Map<String, Object?> toJson();
}

class TextBlock extends Block {
  TextBlock(
    this.spans, {
    this.kind = TextKind.paragraph,
    this.level = 0,
    this.alignment = TextAlignment.start,
    this.indent = 0,
    this.marker,
  });

  final List<Span> spans;
  final TextKind kind;

  /// 1 to 6 for a heading, otherwise 0.
  final int level;
  final TextAlignment alignment;

  /// How many steps the block is set in from the margin: quotes, nested lists.
  final int indent;

  /// The bullet or number in front of a list item.
  final String? marker;

  @override
  late final int length = spans.fold(0, (sum, span) => sum + span.text.length);

  String get text => spans.map((span) => span.text).join();

  @override
  Map<String, Object?> toJson() => {
    's': [for (final span in spans) span.toJson()],
    if (kind != TextKind.paragraph) 'k': kind.index,
    if (level != 0) 'l': level,
    if (alignment != TextAlignment.start) 'a': alignment.index,
    if (indent != 0) 'i': indent,
    if (marker != null) 'm': marker,
  };
}

class ImageBlock extends Block {
  const ImageBlock(this.file, {required this.width, required this.height, this.alt});

  /// Path of the image inside the parsed book's folder.
  final String file;
  final int width;
  final int height;
  final String? alt;

  @override
  int get length => 100;

  @override
  Map<String, Object?> toJson() => {'img': file, 'w': width, 'h': height, if (alt != null) 'alt': alt};
}

class RuleBlock extends Block {
  const RuleBlock();

  @override
  int get length => 0;

  @override
  Map<String, Object?> toJson() => {'hr': 1};
}

/// A place inside one chapter: a block and a character within it.
typedef Anchor = ({int block, int offset});

/// One file of the book's reading order.
class Chapter {
  Chapter(this.blocks, this.anchors);

  factory Chapter.fromJson(Map<String, dynamic> json) {
    return Chapter(
      [for (final block in json['blocks'] as List<dynamic>) Block.fromJson(block as Map<String, dynamic>)],
      {
        for (final entry in (json['anchors'] as Map<String, dynamic>? ?? const {}).entries)
          entry.key: (block: (entry.value as List<dynamic>)[0] as int, offset: entry.value[1] as int),
      },
    );
  }

  final List<Block> blocks;

  /// Named places that links and the table of contents point to.
  final Map<String, Anchor> anchors;

  late final int length = blocks.fold(0, (sum, block) => sum + block.length);

  Map<String, Object?> toJson() => {
    'blocks': [for (final block in blocks) block.toJson()],
    if (anchors.isNotEmpty)
      'anchors': {
        for (final entry in anchors.entries) entry.key: [entry.value.block, entry.value.offset],
      },
  };
}

/// A place in a book. It does not depend on text size or screen width.
class Position implements Comparable<Position> {
  const Position(this.chapter, [this.block = 0, this.offset = 0]);

  factory Position.fromJson(Map<String, dynamic> json) {
    return Position(json['chapter'] as int, json['block'] as int? ?? 0, json['offset'] as int? ?? 0);
  }

  static const start = Position(0);

  final int chapter;
  final int block;

  /// Characters into the block.
  final int offset;

  Map<String, Object?> toJson() => {'chapter': chapter, 'block': block, 'offset': offset};

  @override
  int compareTo(Position other) {
    if (chapter != other.chapter) return chapter.compareTo(other.chapter);
    if (block != other.block) return block.compareTo(other.block);
    return offset.compareTo(other.offset);
  }

  @override
  bool operator ==(Object other) =>
      other is Position && other.chapter == chapter && other.block == block && other.offset == offset;

  @override
  int get hashCode => Object.hash(chapter, block, offset);

  @override
  String toString() => 'Position($chapter, $block, $offset)';
}

class TocEntry {
  const TocEntry(this.title, this.depth, this.chapter, this.block);

  factory TocEntry.fromJson(Map<String, dynamic> json) {
    return TocEntry(json['t'] as String, json['d'] as int? ?? 0, json['c'] as int, json['b'] as int? ?? 0);
  }

  final String title;

  /// 0 for a top-level entry, 1 for one nested inside it, and so on.
  final int depth;
  final int chapter;
  final int block;

  Position get position => Position(chapter, block);

  Map<String, Object?> toJson() => {'t': title, if (depth != 0) 'd': depth, 'c': chapter, if (block != 0) 'b': block};
}

/// The size of one chapter, known without loading its text.
typedef ChapterSize = ({int blocks, int length});

/// Everything about a book that is needed before any chapter is loaded.
class BookIndex {
  BookIndex({required this.title, this.author, this.language, this.cover, required this.chapters, required this.toc});

  factory BookIndex.fromJson(Map<String, dynamic> json) {
    return BookIndex(
      title: json['title'] as String,
      author: json['author'] as String?,
      language: json['language'] as String?,
      cover: json['cover'] as String?,
      chapters: [
        for (final chapter in json['chapters'] as List<dynamic>)
          (blocks: (chapter as List<dynamic>)[0] as int, length: chapter[1] as int),
      ],
      toc: [for (final entry in json['toc'] as List<dynamic>) TocEntry.fromJson(entry as Map<String, dynamic>)],
    );
  }

  /// Raised when the stored form changes, so old parsed books are parsed again.
  static const version = 1;

  final String title;
  final String? author;
  final String? language;

  /// Path of the cover image inside the parsed book's folder.
  final String? cover;
  final List<ChapterSize> chapters;
  final List<TocEntry> toc;

  late final int length = chapters.fold(0, (sum, chapter) => sum + chapter.length);
  late final int blockCount = chapters.fold(0, (sum, chapter) => sum + chapter.blocks);

  Map<String, Object?> toJson() => {
    'version': version,
    'title': title,
    if (author != null) 'author': author,
    if (language != null) 'language': language,
    if (cover != null) 'cover': cover,
    'chapters': [
      for (final chapter in chapters) [chapter.blocks, chapter.length],
    ],
    'toc': [for (final entry in toc) entry.toJson()],
  };
}
