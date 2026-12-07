import 'package:flutter_test/flutter_test.dart';
import 'package:alice/book/model.dart';
import 'package:alice/epub/style_hints.dart';

void main() {
  test('finds emphasis set through classes and tags', () {
    final hints = StyleHints.parse('''
      .calibre5 { font-style: italic }
      span.b, strong { font-weight: 700; color: red }
      p.c { text-align: center; }
      .sc { font-variant: small-caps }
      .u { text-decoration: underline }
    ''');
    expect(hints.lookup('span', ['calibre5']).set, SpanStyle.italic);
    expect(hints.lookup('span', ['b']).set, SpanStyle.bold);
    expect(hints.lookup('div', ['b']).set, 0);
    expect(hints.lookup('strong', []).set, SpanStyle.bold);
    expect(hints.lookup('p', ['c']).alignment, TextAlignment.center);
    expect(hints.lookup('span', ['sc', 'u']).set, SpanStyle.smallCaps | SpanStyle.underline);
  });

  test('a later rule can switch a style off again', () {
    final hints = StyleHints.parse('em { font-style: normal } .plain { font-weight: normal }');
    expect(hints.lookup('em', []).apply(SpanStyle.italic), 0);
    expect(hints.lookup('b', ['plain']).apply(SpanStyle.bold | SpanStyle.italic), SpanStyle.italic);
  });

  test('reads sizes, raised text, indents and hidden elements', () {
    final hints = StyleHints.parse('''
      .note { font-size: 0.8em } .big { font-size: 1.2em } .pct { font-size: 75% }
      .sup { vertical-align: super; font-size: 0.7em }
      .in { margin-left: 2em } .in2 { margin: 0 0 0 10% } .tight { margin-left: 0.5em }
      .gone { display: none }
    ''');
    expect(hints.lookup('p', ['note']).set, SpanStyle.small);
    expect(hints.lookup('p', ['big']).isNone, isTrue);
    expect(hints.lookup('p', ['pct']).set, SpanStyle.small);
    expect(hints.lookup('span', ['sup']).set, SpanStyle.superscript);
    expect(hints.lookup('p', ['in']).indent, isTrue);
    expect(hints.lookup('p', ['in2']).indent, isTrue);
    expect(hints.lookup('p', ['tight']).indent, isFalse);
    expect(hints.lookup('p', ['gone']).hidden, isTrue);
  });

  test('ignores rules it could apply wrongly', () {
    final hints = StyleHints.parse('''
      /* a comment { font-style: italic } */
      @font-face { font-family: x; font-style: italic }
      body { font-style: italic; margin-left: 5em }
      div.notes p { font-size: 0.8em }
      p:first-letter { font-weight: bold }
      #id { font-weight: bold }
      .poem .line { font-style: italic }
      @media (min-width: 1px) { .m { font-weight: bold } }
    ''');
    expect(hints.lookup('body', []).isNone, isTrue);
    expect(hints.lookup('p', []).isNone, isTrue);
    expect(hints.lookup('span', ['line']).set, SpanStyle.italic);
    expect(hints.lookup('span', ['m']).set, SpanStyle.bold);
  });

  test('reads a style attribute', () {
    final hint = StyleHints.declarations('font-style:italic; TEXT-ALIGN: right !important');
    expect(hint.set, SpanStyle.italic);
    expect(hint.alignment, TextAlignment.end);
  });
}
