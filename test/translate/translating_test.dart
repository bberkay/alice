import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alice/translate/translating.dart';
import 'package:alice/translate/translation_cache.dart';
import 'package:alice/translate/translator.dart';

import '../support/fake_translator.dart';

void main() {
  late Directory folder;
  late File file;
  late FakeTranslator translator;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('alice-translating-');
    file = File('${folder.path}/translations/book.json');
    translator = FakeTranslator();
  });

  tearDown(() => folder.deleteSync(recursive: true));

  Translating start() => Translating(translator, TranslationCache(file));

  test('nothing is sent while the selection is still being stretched', () {
    fakeAsync((clock) {
      final translating = start();
      for (final text in ['The', 'The quick', 'The quick brown', 'The quick brown fox']) {
        translating.select(text);
        clock.elapse(const Duration(milliseconds: 200));
      }
      expect(translator.asked, isEmpty);
      expect(translating.selected, 'The quick brown fox');
      expect(translating.result, isNull);

      clock.elapse(const Duration(milliseconds: 400));
      expect(translator.asked, ['The quick brown fox']);
      expect(translating.result!.text, 'The quick brown fox in Turkish');
    });
  });

  test('letting go sends it at once', () {
    fakeAsync((clock) {
      final translating = start();
      translating.select('A  sentence\nover two lines.');
      translating.settle();
      clock.flushMicrotasks();
      // Tidied on the way: line ends and runs of spaces are single spaces.
      expect(translator.asked, ['A sentence over two lines.']);
      expect(translating.result, isNotNull);
      clock.elapse(const Duration(seconds: 2));
      expect(translator.asked, hasLength(1));
    });
  });

  test('what was translated before needs no request, also the next time the book is open', () {
    fakeAsync((clock) {
      final first = start();
      first.select('house');
      first.settle();
      clock.flushMicrotasks();
      first.select(null);
      expect(first.selected, isNull);
      expect(first.result, isNull);

      // Selected again: there on letting go, without asking anyone.
      first.select('house');
      expect(first.result, isNull);
      first.settle();
      expect(first.result!.text, 'house in Turkish');
      expect(translator.asked, hasLength(1));

      final later = start();
      later.select(' house ');
      clock.elapse(const Duration(milliseconds: 600));
      expect(later.result!.text, 'house in Turkish');
      expect(translator.asked, hasLength(1));
    });
  });

  test('one request is out at a time, and the last selection gets the answer', () {
    fakeAsync((clock) {
      final translating = start();
      translator.delay = const Duration(seconds: 1);
      translating.select('first');
      translating.settle();
      clock.elapse(const Duration(milliseconds: 100));
      translating.select('second');
      translating.settle();
      clock.elapse(const Duration(milliseconds: 100));
      translating.select('third');
      translating.settle();
      expect(translator.asked, ['first']);

      clock.elapse(const Duration(seconds: 1));
      // The answer to "first" is not shown for "third", and "second" is never asked.
      expect(translating.result, isNull);
      expect(translator.asked, ['first', 'third']);
      clock.elapse(const Duration(seconds: 1));
      expect(translating.result!.text, 'third in Turkish');
    });
  });

  test('a failure is said in one line and is not remembered', () {
    fakeAsync((clock) {
      final translating = start();
      translator.failure = TranslationFailure.noConnection;
      translating.select('house');
      translating.settle();
      clock.flushMicrotasks();
      expect(translating.failure, 'No connection');
      expect(translating.result, isNull);

      // With the connection back, selecting it again asks again.
      translator.failure = null;
      translating.select(null);
      translating.select('house');
      translating.settle();
      clock.flushMicrotasks();
      expect(translating.failure, isNull);
      expect(translating.result!.text, 'house in Turkish');
    });
  });

  test('a selection without a single letter is nothing to translate', () {
    fakeAsync((clock) {
      final translating = start();
      for (final text in ['', '   ', '1984', '— … !', null]) {
        translating.select(text);
        clock.elapse(const Duration(seconds: 1));
        expect(translating.selected, isNull, reason: '"$text"');
      }
      expect(translator.asked, isEmpty);
    });
  });

  test('listeners hear of a selection and of its answer', () {
    fakeAsync((clock) {
      final translating = start();
      var heard = 0;
      translating.addListener(() => heard++);
      translating.select('house');
      expect(heard, 1);
      translating.select('house');
      expect(heard, 1);
      clock.elapse(const Duration(seconds: 1));
      expect(heard, 2);
    });
  });

  test('the store of translations survives a damaged file', () {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('{"house": {"t": "ev"}, "broken": ');
    final cache = TranslationCache(file);
    expect(cache.get('house'), isNull);
    cache.put('tree', const Translation('ağaç'));
    expect(TranslationCache(file).get('tree')!.text, 'ağaç');
  });
}
