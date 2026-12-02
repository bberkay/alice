import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/book/model.dart';
import 'package:leaf/epub/epub_parser.dart';

import '../support/epub_fixture.dart';

const _ncx = '''<?xml version="1.0"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>
  <navPoint id="a"><navLabel><text>Part  One</text></navLabel><content src="one.xhtml"/>
    <navPoint id="b"><navLabel><text>Second section</text></navLabel><content src="one.xhtml#second"/></navPoint>
  </navPoint>
  <navPoint id="c"><navLabel><text>Notes</text></navLabel><content src="notes.xhtml"/></navPoint>
  <navPoint id="d"><navLabel><text>Gone</text></navLabel><content src="missing.xhtml"/></navPoint>
</navMap></ncx>''';

List<Span> spansOf(Block block) => (block as TextBlock).spans;

void main() {
  final book = parseEpub(
    buildEpub(
      title: 'Kısa Dünya',
      author: 'İlk Yazar',
      ncx: _ncx,
      css: '.i { font-style: italic }',
      metadata: '<meta name="cover" content="x4"/>',
      chapters: {
        'one.xhtml': xhtml(
          '<h1>One</h1><p>First<a href="notes.xhtml#n1"><sup>1</sup></a> and <a href="notes.xhtml#n2">[2]</a>.</p>'
          '<h2 id="second">Second</h2><p class="i">Slanted, see <a href="#second">above</a>, '
          '<a href="lost.xhtml">nowhere</a> or <a href="https://example.org/">outside</a>.</p>'
          '<p><img src="images/map.png" alt="Map"/></p>',
        ),
        'text/two.xhtml': xhtml(
          '<p>Back to <a href="../one.xhtml">the start</a>.</p><p><img src="../images/map.png"/></p>',
        ),
        'notes.xhtml': xhtml('<p id="n1">1. A note.</p><p id="n2">2. Another.</p>'),
      },
      extra: {'images/map.png': fakePng(600, 400), 'images/cover.png': fakePng(300, 450)},
    ),
  );

  test('reads the title, the author and the chapters in order', () {
    expect(book.index.title, 'Kısa Dünya');
    expect(book.index.author, 'İlk Yazar');
    expect(book.index.language, 'en');
    expect(book.chapters, hasLength(3));
    expect(book.index.chapters.map((chapter) => chapter.blocks), [5, 2, 2]);
    expect(book.index.length, book.chapters.fold<int>(0, (sum, chapter) => sum + chapter.length));
  });

  test('builds the table of contents, nested and pointing at blocks', () {
    expect(book.index.toc.map((entry) => (entry.title, entry.depth, entry.chapter, entry.block)), [
      ('Part One', 0, 0, 0),
      ('Second section', 1, 0, 2),
      ('Notes', 0, 2, 0),
    ]);
  });

  test('points links at chapters and marks links to notes', () {
    final first = spansOf(book.chapters[0].blocks[1]);
    expect(first[1].link, '2#n1');
    expect(first[1].has(SpanStyle.noteRef), isTrue);
    expect(first[3].link, '2#n2');
    expect(first[3].has(SpanStyle.noteRef), isTrue);

    final second = spansOf(book.chapters[0].blocks[3]);
    expect(second.map((span) => (span.text, span.link)), [
      ('Slanted, see ', null),
      ('above', '0#second'),
      (', nowhere or ', null),
      ('outside', 'https://example.org/'),
      ('.', null),
    ]);
    expect(second[1].has(SpanStyle.noteRef), isFalse);
    expect(second[0].has(SpanStyle.italic), isTrue);

    expect(spansOf(book.chapters[1].blocks[0])[1].link, '0');
  });

  test('copies each image once and reads its size', () {
    final image = book.chapters[0].blocks[4] as ImageBlock;
    expect((image.width, image.height, image.alt), (600, 400, 'Map'));
    expect((book.chapters[1].blocks[1] as ImageBlock).file, image.file);
    expect(book.images.keys, containsAll([image.file, book.index.cover]));
    expect(book.images, hasLength(2));
  });

  test('takes the cover the book names', () {
    expect(book.images[book.index.cover], fakePng(300, 450));
  });

  test('survives being written as JSON and read back', () {
    final index = BookIndex.fromJson(jsonDecode(jsonEncode(book.index.toJson())) as Map<String, dynamic>);
    expect(index.title, book.index.title);
    expect(index.toc.map((entry) => entry.position), book.index.toc.map((entry) => entry.position));
    expect(index.length, book.index.length);
    for (final chapter in book.chapters) {
      final copy = Chapter.fromJson(jsonDecode(jsonEncode(chapter.toJson())) as Map<String, dynamic>);
      expect(jsonEncode(copy.toJson()), jsonEncode(chapter.toJson()));
      expect(copy.anchors, chapter.anchors);
    }
  });

  test('reads an EPUB 3 table of contents', () {
    final book = parseEpub(
      buildEpub(
        chapters: {'a.xhtml': xhtml('<p>a</p><p id="x">b</p>'), 'b.xhtml': xhtml('<p>c</p>')},
        nav: xhtml(
          '<nav epub:type="landmarks"><ol><li><a href="b.xhtml">Wrong list</a></li></ol></nav>'
          '<nav epub:type="toc"><ol><li><a href="a.xhtml">A</a><ol><li><a href="a.xhtml#x">Inner</a></li></ol></li>'
          '<li><a href="b.xhtml">B</a></li></ol></nav>',
        ),
      ),
    );
    expect(book.index.toc.map((entry) => (entry.title, entry.depth, entry.chapter, entry.block)), [
      ('A', 0, 0, 0),
      ('Inner', 1, 0, 1),
      ('B', 0, 1, 0),
    ]);
  });

  test('understands elements closed the XHTML way', () {
    final book = parseEpub(
      buildEpub(chapters: {'a.xhtml': xhtml('<p><a id="p1"/>One <span class="x"/>two<br/>three</p><div/><p>Four</p>')}),
    );
    final blocks = book.chapters.single.blocks.cast<TextBlock>();
    expect(blocks.map((block) => block.text), ['One two\nthree', 'Four']);
    expect(blocks.first.spans.every((span) => span.link == null), isTrue);
  });

  test('treats a style that covers most of the book as its base style', () {
    final small = parseEpub(
      buildEpub(
        css: 'p { font-size: 0.8em } .n { font-size: 0.7em }',
        chapters: {'a.xhtml': xhtml('<p>All of the text is small here.</p><p class="n">So is this.</p>')},
      ),
    );
    expect(
      small.chapters.single.blocks.cast<TextBlock>().every((block) => block.spans.every((span) => span.style == 0)),
      isTrue,
    );

    final mixed = parseEpub(
      buildEpub(
        css: '.n { font-size: 0.7em }',
        chapters: {
          'a.xhtml': xhtml('<p>Most of the text is of the usual size in this one.</p><p class="n">A note.</p>'),
        },
      ),
    );
    expect(spansOf(mixed.chapters.single.blocks[1]).single.has(SpanStyle.small), isTrue);
  });

  test('falls back to the first picture for a cover, and to a given title', () {
    final book = parseEpub(
      buildEpub(
        title: '',
        chapters: {'a.xhtml': xhtml('<p><img src="pic.png"/></p>')},
        extra: {'pic.png': fakePng(100, 150)},
      ),
      fallbackTitle: 'From the file name',
    );
    expect(book.index.title, 'From the file name');
    expect(book.index.cover, isNotNull);
  });

  test('refuses files that are not books', () {
    expect(() => parseEpub(Uint8List.fromList(utf8.encode('not a zip at all'))), throwsA(isA<BookFormatException>()));
  });

  test('refuses a book with nothing in it', () {
    final empty = buildEpub(chapters: {'a.xhtml': xhtml(''), 'b.xhtml': xhtml('<p> </p>')});
    expect(
      () => parseEpub(empty),
      throwsA(isA<BookFormatException>().having((e) => e.message, 'message', contains('nothing in it'))),
    );
  });

  test('refuses copy-protected books', () {
    final protected = buildEpub(
      chapters: {'a.xhtml': xhtml('<p>a</p>')},
      outside: {
        'META-INF/encryption.xml': utf8.encode('<encryption><CipherReference URI="OEBPS/a.xhtml"/></encryption>'),
      },
    );
    expect(
      () => parseEpub(protected),
      throwsA(isA<BookFormatException>().having((e) => e.message, 'message', contains('copy-protected'))),
    );
  });
}
