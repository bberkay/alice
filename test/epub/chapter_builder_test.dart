import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import 'package:alice/book/model.dart';
import 'package:alice/epub/chapter_builder.dart';
import 'package:alice/epub/style_hints.dart';

Chapter build(String body, {String css = ''}) {
  final builder = ChapterBuilder(
    hints: StyleHints.parse(css),
    resolveLink: (href) => href.startsWith('#') ? 'this.xhtml$href' : href,
    resolveImage: (source, alt) => source.endsWith('.svg') ? null : ImageBlock(source, width: 10, height: 20, alt: alt),
  );
  return builder.build(html.parse('<html><body>$body</body></html>').body!);
}

List<TextBlock> texts(Chapter chapter) => chapter.blocks.whereType<TextBlock>().toList();

void main() {
  test('collapses whitespace and drops empty paragraphs', () {
    final chapter = build('<p>  One\n   two  </p>\n<p> \n </p><p>&nbsp;</p><div>Three</div>');
    expect(texts(chapter).map((block) => block.text), ['One two', 'Three']);
  });

  test('keeps a space between inline elements but not at the edges', () {
    final chapter = build('<p><i>One</i> <b>two</b>three <span> four </span></p>');
    expect(texts(chapter).single.text, 'One twothree four');
  });

  test('carries styles from tags, merging neighbours', () {
    final spans = texts(build('<p>a<em>b<strong>c</strong></em><em>d</em><sup>1</sup></p>')).single.spans;
    expect(spans.map((span) => span.text), ['a', 'b', 'c', 'd', '1']);
    expect(spans.map((span) => span.style), [
      0,
      SpanStyle.italic,
      SpanStyle.italic | SpanStyle.bold,
      SpanStyle.italic,
      SpanStyle.superscript,
    ]);
  });

  test('takes styles from classes and style attributes', () {
    final chapter = build(
      '<p class="c">A <span class="i">slanted</span> <span style="font-weight: bold">heavy</span> line</p>'
      '<p class="gone">hidden</p>',
      css: '.i { font-style: italic } .c { text-align: center } .gone { display: none }',
    );
    final block = texts(chapter).single;
    expect(block.alignment, TextAlignment.center);
    expect(block.spans.map((span) => (span.text, span.style)), [
      ('A ', 0),
      ('slanted', SpanStyle.italic),
      (' ', 0),
      ('heavy', SpanStyle.bold),
      (' line', 0),
    ]);
  });

  test('marks headings with their level', () {
    final blocks = texts(build('<h1>Top</h1><h3>Third <i>one</i></h3><p>Text</p>'));
    expect(blocks.map((block) => (block.kind, block.level)), [
      (TextKind.heading, 1),
      (TextKind.heading, 3),
      (TextKind.paragraph, 0),
    ]);
  });

  test('numbers and nests lists', () {
    final blocks = texts(
      build('<ul><li>a</li><li>b<ol start="4"><li>c</li><li><p>d</p><p>e</p></li></ol></li></ul><p>after</p>'),
    );
    expect(blocks.map((block) => (block.text, block.marker, block.indent, block.kind)), [
      ('a', '•', 0, TextKind.listItem),
      ('b', '•', 0, TextKind.listItem),
      ('c', '4.', 1, TextKind.listItem),
      ('d', '5.', 1, TextKind.listItem),
      ('e', null, 1, TextKind.listItem),
      ('after', null, 0, TextKind.paragraph),
    ]);
  });

  test('sets quotes in and reads alignment', () {
    final blocks = texts(
      build('<blockquote><p>q</p><blockquote>deep</blockquote></blockquote><p align="right">r</p><center>c</center>'),
    );
    expect(blocks.map((block) => (block.text, block.indent, block.alignment)), [
      ('q', 1, TextAlignment.start),
      ('deep', 2, TextAlignment.start),
      ('r', 0, TextAlignment.end),
      ('c', 0, TextAlignment.center),
    ]);
  });

  test('turns line breaks into new lines and rules into blocks', () {
    final chapter = build('<p><br/>one<br/>two</p><hr/><p>three</p>');
    expect(chapter.blocks[0], isA<TextBlock>().having((block) => block.text, 'text', 'one\ntwo'));
    expect(chapter.blocks[1], isA<RuleBlock>());
    expect(chapter.blocks, hasLength(3));
  });

  test('puts each table row on one line', () {
    final blocks = texts(
      build('<table><tr><th>Year</th><th>Place</th></tr><tr><td><p>1984</p></td><td>London</td></tr></table>'),
    );
    expect(blocks.map((block) => (block.text, block.kind)), [
      ('Year  ·  Place', TextKind.tableRow),
      ('1984  ·  London', TextKind.tableRow),
    ]);
  });

  test('keeps whitespace in preformatted text', () {
    final block = texts(build('<pre>a\n  b</pre>')).single;
    expect(block.text, 'a\n  b');
    expect(block.kind, TextKind.preformatted);
  });

  test('records where anchors are', () {
    final chapter = build(
      '<div id="top"></div><p id="first">One <a id="mid"></a>two</p><h2 id="head">H</h2><p>x</p><a name="end"></a>',
    );
    expect(chapter.anchors, {
      'top': (block: 0, offset: 0),
      'first': (block: 0, offset: 0),
      'mid': (block: 0, offset: 4),
      'head': (block: 1, offset: 0),
      'end': (block: 2, offset: 0),
    });
  });

  test('records the id of the page itself', () {
    final document = html.parse('<html id="doc"><body id="page"><p>x</p></body></html>');
    final builder = ChapterBuilder(hints: StyleHints.empty, resolveLink: (href) => href, resolveImage: (_, _) => null);
    expect(builder.build(document.body!).anchors, {'doc': (block: 0, offset: 0), 'page': (block: 0, offset: 0)});
  });

  test('resolves links and marks declared note references', () {
    final spans = texts(
      build('<p>See <a href="#n1" epub:type="noteref">1</a> and <a href="other.xhtml#x">there</a>.</p>'),
    ).single.spans;
    expect(spans.map((span) => (span.text, span.link)), [
      ('See ', null),
      ('1', 'this.xhtml#n1'),
      (' and ', null),
      ('there', 'other.xhtml#x'),
      ('.', null),
    ]);
    expect(spans[1].has(SpanStyle.noteRef), isTrue);
    expect(spans[3].has(SpanStyle.noteRef), isFalse);
  });

  test('leaves out printed page numbers but keeps their anchors', () {
    final chapter = build('<p>before <span epub:type="pagebreak" id="p12">12</span>after</p>');
    expect(texts(chapter).single.text, 'before after');
    expect(chapter.anchors['p12'], (block: 0, offset: 7));
  });

  test('gives images their own block', () {
    final chapter = build(
      '<p>a<img src="x.png" alt="A map"/>b</p><p><img src="bad.svg"/></p><svg><image xlink:href="c.jpg"/></svg>',
    );
    expect(chapter.blocks.map((block) => block is ImageBlock ? block.file : (block as TextBlock).text), [
      'a',
      'x.png',
      'b',
      'c.jpg',
    ]);
    expect((chapter.blocks[1] as ImageBlock).alt, 'A map');
  });

  test('skips scripts and styles', () {
    expect(texts(build('<style>p { color: red }</style><script>var x;</script><p>text</p>')).single.text, 'text');
  });
}
