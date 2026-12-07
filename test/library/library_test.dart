import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/paths.dart';
import 'package:alice/book/model.dart';
import 'package:alice/epub/epub_parser.dart';
import 'package:alice/library/library.dart';

import '../support/epub_fixture.dart';

Uint8List book(String title) => buildEpub(
  title: title,
  chapters: {
    'a.xhtml': xhtml(
      '<h1 id="top">One</h1><p>First paragraph of the first chapter.</p><p id="deep">Second <a href="b.xhtml#n">1</a>.</p>',
    ),
    'empty.xhtml': xhtml(''),
    'b.xhtml': xhtml('<p>Only paragraph of the last chapter.</p><p id="n">A note.</p>'),
  },
  ncx: '''<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>
    <navPoint><navLabel><text>One</text></navLabel><content src="a.xhtml"/></navPoint>
    <navPoint><navLabel><text>Deep</text></navLabel><content src="a.xhtml#deep"/></navPoint>
    <navPoint><navLabel><text>Last</text></navLabel><content src="b.xhtml"/></navPoint>
  </navMap></ncx>''',
);

void main() {
  late Directory temp;
  late AppPaths paths;

  // Covers are another test's business, and drawing a PDF's needs the real app.
  Library newLibrary() => Library(paths, makeCover: (paths, meta) async => false);

  setUp(() {
    temp = Directory.systemTemp.createTempSync('alice-test-');
    paths = AppPaths(temp)..create();
  });

  tearDown(() => temp.deleteSync(recursive: true));

  group('a PDF', () {
    Uint8List pdf(String body) => Uint8List.fromList(utf8.encode('%PDF-1.7\n$body\n%%EOF\n'));

    test('is kept as it is and named after its file', () async {
      final library = newLibrary();
      final meta = await library.add(pdf('one'), name: '/somewhere/Some Writer - A Long_Title.pdf');

      expect(meta.format, 'pdf');
      expect(meta.title, 'A Long Title');
      expect(meta.author, 'Some Writer');
      expect(paths.bookFile(meta.hash, 'pdf').readAsBytesSync(), pdf('one'));
      expect(newLibrary().books.single.title, 'A Long Title');
    });

    test('is added from a file without being read into memory whole', () async {
      final file = File('${temp.path}/Scan 1987.pdf')..writeAsBytesSync(pdf('x' * 3000000));
      final library = newLibrary();
      final meta = await library.addFile(file.path);

      expect(meta.format, 'pdf');
      expect(meta.title, 'Scan 1987');
      expect(meta.author, isNull);
      expect(meta.size, file.lengthSync());
      expect(paths.bookFile(meta.hash, 'pdf').lengthSync(), file.lengthSync());
      // The same file again, by either way in, is the same book.
      expect((await library.addFile(file.path)).hash, meta.hash);
      expect((await library.add(file.readAsBytesSync(), name: 'other name.pdf')).title, 'Scan 1987');
      expect(library.books, hasLength(1));
    });

    test('an EPUB added from a file is parsed like any other', () async {
      final file = File('${temp.path}/b.epub')..writeAsBytesSync(book('From a file'));
      final library = newLibrary();
      final meta = await library.addFile(file.path);
      expect(meta.format, 'epub');
      expect(meta.title, 'From a file');
      expect((await library.open(meta)).index.title, 'From a file');
    });

    test('a file that is neither is refused, and so is one that is gone', () async {
      final file = File('${temp.path}/notes.txt')..writeAsStringSync('just words');
      final library = newLibrary();
      await expectLater(library.addFile(file.path), throwsA(isA<BookFormatException>()));
      await expectLater(library.addFile('${temp.path}/missing.pdf'), throwsA(isA<BookFormatException>()));
      expect(library.books, isEmpty);
    });
  });

  test('names a book after its file when it has to', () {
    expect(namesFrom('Jane Austen - Emma.epub'), (title: 'Emma', author: 'Jane Austen'));
    expect(namesFrom('/a/b/plain_name.pdf'), (title: 'plain name', author: null));
    expect(namesFrom('1813 - a novel.pdf'), (title: '1813 - a novel', author: null));
    expect(namesFrom('A - B - C.pdf'), (title: 'B - C', author: 'A'));
    expect(namesFrom('.pdf').title, isNotEmpty);
    expect(namesFrom('A Long Title (Some Writer) (Z-Library).pdf'), (title: 'A Long Title', author: 'Some Writer'));
    expect(namesFrom('Just a Title (z-lib.org).pdf'), (title: 'Just a Title', author: null));
    expect(namesFrom('Stories (1987).pdf'), (title: 'Stories (1987)', author: null));
    expect(namesFrom('Teaching of Someone () (Z-Library).pdf'), (title: 'Teaching of Someone', author: null));
  });

  test('adding a book stores its file, its details and its parsed form', () async {
    final library = newLibrary();
    // Made once: a file made a second later differs in the time written into it.
    final file = book('Stored');
    final meta = await library.add(file, name: 'stored.epub');

    expect(meta.title, 'Stored');
    expect(meta.format, 'epub');
    expect(paths.bookFile(meta.hash, 'epub').readAsBytesSync(), file);
    expect(jsonDecode(paths.metaFile(meta.hash).readAsStringSync()), containsPair('title', 'Stored'));
    expect(File('${paths.parsedFolder(meta.hash).path}/index.json').existsSync(), isTrue);
    expect(library.books.single.hash, meta.hash);
  });

  test('adding the same file twice keeps one book', () async {
    final library = newLibrary();
    final first = await library.add(book('Twice'), name: 'a.epub');
    final second = await library.add(book('Twice'), name: 'b.epub');
    expect(second.hash, first.hash);
    expect(second.added, first.added);
    expect(library.books, hasLength(1));
  });

  test('a file that is not a book is refused and leaves nothing behind', () async {
    final library = newLibrary();
    await expectLater(
      library.add(Uint8List.fromList(utf8.encode('plain text')), name: 'notes.epub'),
      throwsA(isA<BookFormatException>()),
    );
    expect(library.books, isEmpty);
    expect(paths.books.listSync(), isEmpty);
  });

  test('the reading place is kept, and orders the books by last read', () async {
    final library = newLibrary();
    final older = await library.add(book('Older'), name: 'older.epub');
    final newer = await library.add(book('Newer'), name: 'newer.epub');
    expect(library.books.first.hash, newer.hash);

    library.saveState(older.hash, const Position(2, 1, 7), 0.5);
    expect(library.books.first.hash, older.hash);
    // The file is written without waiting, so give it a moment.
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final reopened = newLibrary();
    expect(reopened.books.map((book) => book.title), ['Older', 'Newer']);
    final state = reopened.stateOf(older.hash)!;
    expect(state.position, const Position(2, 1, 7));
    expect(state.progress, 0.5);
    expect(reopened.stateOf(newer.hash), isNull);
  });

  group('an open book', () {
    test('counts blocks across chapters, skipping an empty one', () async {
      final library = newLibrary();
      final open = await library.open(await library.add(book('Open'), name: 'open.epub'));

      expect(open.index.chapters.map((chapter) => chapter.blocks), [3, 0, 2]);
      expect(open.blockCount, 5);
      expect(open.globalIndex(const Position(0, 2)), 2);
      expect(open.globalIndex(const Position(2, 1)), 4);
      expect(open.positionOf(2), const Position(0, 2));
      expect(open.positionOf(3), const Position(2));
      expect(open.positionOf(4, 9), const Position(2, 1, 9));
      expect(open.startsChapter(3), isTrue);
      expect(open.startsChapter(4), isFalse);
    });

    test('measures progress by characters', () async {
      final library = newLibrary();
      final open = await library.open(await library.add(book('Progress'), name: 'p.epub'));

      expect(open.progressAt(Position.start), 0);
      final places = [
        const Position(0, 1),
        const Position(0, 1, 10),
        const Position(0, 2),
        const Position(2),
        const Position(2, 1),
        const Position(2, 1, 7),
      ];
      // Before a chapter is in memory its blocks are taken to be of equal length.
      final rough = places.map(open.progressAt).toList();
      expect(rough, orderedEquals([...rough]..sort()));

      await open.loadRest();
      final values = places.map(open.progressAt).toList();
      expect(values, orderedEquals([...values]..sort()));
      expect(values.toSet(), hasLength(places.length));
      expect(values.last, 1.0);
    });

    test('follows links and finds the current entry of the contents', () async {
      final library = newLibrary();
      final open = await library.open(await library.add(book('Links'), name: 'l.epub'));

      expect(open.resolveLink('2#n'), const Position(2, 1));
      expect(open.resolveLink('2#missing'), const Position(2));
      expect(open.resolveLink('0'), Position.start);
      expect(open.resolveLink('9'), isNull);
      expect(open.resolveLink('https://example.org'), isNull);

      expect(open.tocEntryAt(const Position(0, 1))!.title, 'One');
      expect(open.tocEntryAt(const Position(0, 2, 5))!.title, 'Deep');
      expect(open.tocEntryAt(const Position(2, 1))!.title, 'Last');
    });

    test('reads a chapter when it is first needed, and the rest in the background', () async {
      final library = newLibrary();
      final open = await library.open(await library.add(book('Lazy'), name: 'lazy.epub'));

      expect(open.chapterIfLoaded(2), isNull);
      expect((open.blockAt(4) as TextBlock).text, 'A note.');
      expect(open.chapterIfLoaded(2), isNotNull);
      expect(open.chapterIfLoaded(0), isNull);
      expect(open.blockAt(-1), isNull);
      expect(open.blockAt(open.blockCount), isNull);

      await open.loadRest();
      expect(open.chapterIfLoaded(0), isNotNull);
    });

    test('is parsed again when its parsed form is gone', () async {
      final library = newLibrary();
      final meta = await library.add(book('Again'), name: 'again.epub');
      paths.parsedFolder(meta.hash).deleteSync(recursive: true);

      final open = await library.open(meta);
      expect(open.index.title, 'Again');
      expect((open.chapter(0).blocks.first as TextBlock).text, 'One');
    });
  });
}
