import 'dart:typed_data';

import 'epub_fixture.dart';

/// The text of a paragraph in [readingBook], so tests can look for it.
String paragraph(int chapter, int number) =>
    'Chapter $chapter, paragraph $number. ' * 3 +
    'It goes on for a few lines so that the screen holds only some of them.';

/// A book of three chapters of forty paragraphs each, with a table of
/// contents, a note and a link, for tests that read.
Uint8List readingBook() {
  String chapter(int number) {
    final body = StringBuffer('<h1 id="top">Chapter $number</h1>');
    for (var i = 1; i <= 40; i++) {
      body.write('<p id="p$i">${paragraph(number, i)}');
      if (number == 1 && i == 2) {
        body.write('<a href="notes.xhtml#n1"><sup>1</sup></a> <a href="c3.xhtml#p30">Onwards</a>');
      }
      body.write('</p>');
    }
    return xhtml(body.toString());
  }

  return buildEpub(
    title: 'A Book to Read',
    chapters: {
      'c1.xhtml': chapter(1),
      'c2.xhtml': chapter(2),
      'c3.xhtml': chapter(3),
      'notes.xhtml': xhtml(
        '<h1>Notes</h1><p id="n1">1. This is the note for the first chapter.</p><p>2. Another note.</p>',
      ),
    },
    ncx: '''<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>
      <navPoint><navLabel><text>Chapter 1</text></navLabel><content src="c1.xhtml"/></navPoint>
      <navPoint><navLabel><text>Chapter 2</text></navLabel><content src="c2.xhtml"/></navPoint>
      <navPoint><navLabel><text>Chapter 3</text></navLabel><content src="c3.xhtml"/>
        <navPoint><navLabel><text>Its thirtieth paragraph</text></navLabel><content src="c3.xhtml#p30"/></navPoint>
      </navPoint>
      <navPoint><navLabel><text>Notes</text></navLabel><content src="notes.xhtml"/></navPoint>
    </navMap></ncx>''',
  );
}
