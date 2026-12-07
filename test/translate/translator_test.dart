import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:alice/translate/translator.dart';

/// Answers the way Google does, shortened.
String answer(String translated, {String from = 'en', List<Map<String, Object>> dict = const []}) {
  return jsonEncode({
    'sentences': [
      {'trans': translated, 'orig': 'whatever'},
    ],
    if (dict.isNotEmpty) 'dict': dict,
    'src': from,
  });
}

/// The other meanings in a translation, a line for each kind of word.
List<String> lines(Translation translation) => [
  for (final meanings in translation.meanings) '${meanings.kind}: ${meanings.words.join(', ')}',
];

void main() {
  group('reading an answer', () {
    test('joins the sentences into one translation', () {
      final read = parseGoogle({
        'sentences': [
          {'trans': 'Birinci cümle. ', 'orig': 'First sentence. '},
          {'trans': 'İkinci cümle.', 'orig': 'Second sentence.'},
          {'src_translit': 'no translation in this one'},
        ],
        'src': 'en',
      });
      expect(read.translation.text, 'Birinci cümle. İkinci cümle.');
      expect(read.translation.meanings, isEmpty);
      expect(read.from, 'en');
    });

    test('takes the other meanings of a single word, the likeliest few of each kind', () {
      final read = parseGoogle({
        'sentences': [
          {'trans': 'ev', 'orig': 'house'},
        ],
        'dict': [
          {
            'pos': 'isim',
            'terms': ['ev', 'konut', 'hane', 'meclis', 'mesken', 'ev halkı', 'şirket', 'yurt'],
          },
          {
            'pos': 'fiil',
            'terms': ['barındırmak', 'ev sağlamak'],
          },
          {
            'pos': 'sıfat',
            'terms': ['Ev'],
          },
        ],
        'src': 'en',
      });
      expect(lines(read.translation), [
        'isim: konut, hane, meclis, mesken, ev halkı',
        'fiil: barındırmak, ev sağlamak',
      ]);
    });

    test('refuses an answer without a translation', () {
      expect(() => parseGoogle({'src': 'en'}), throwsFormatException);
    });

    test('a translation survives being written down and read back', () {
      const translation = Translation(
        'ev',
        meanings: [
          (kind: 'isim', words: ['konut', 'hane']),
        ],
      );
      final back = Translation.fromJson(jsonDecode(jsonEncode(translation.toJson())) as Map<String, dynamic>);
      expect(back.text, 'ev');
      expect(lines(back), ['isim: konut, hane']);
      expect(const Translation('yalnız').toJson(), {'t': 'yalnız'});
    });
  });

  group('asking Google', () {
    test('sends the text as a form and asks for Turkish', () async {
      late Uri address;
      late String form;
      final translator = GoogleTranslator(
        send: (to, body) async {
          address = to;
          form = body;
          return (status: 200, body: answer('Merhaba dünya'));
        },
      );
      final translation = await translator.translate('Hello world & more');
      expect(translation.text, 'Merhaba dünya');
      expect(address.host, 'translate.googleapis.com');
      expect(address.queryParameters['tl'], 'tr');
      expect(address.queryParameters['sl'], 'auto');
      expect(address.queryParametersAll['dt'], ['t', 'bd']);
      expect(form, 'q=Hello+world+%26+more');
    });

    test('puts Turkish text into English instead', () async {
      final asked = <String?>[];
      final translator = GoogleTranslator(
        send: (to, body) async {
          asked.add(to.queryParameters['tl']);
          return to.queryParameters['tl'] == 'tr'
              ? (status: 200, body: answer('Yağmur yağıyordu.', from: 'tr'))
              : (status: 200, body: answer('It was raining.', from: 'tr'));
        },
      );
      expect((await translator.translate('Yağmur yağıyordu.')).text, 'It was raining.');
      expect(asked, ['tr', 'en']);
    });

    test('says so in one line when there is no connection', () async {
      for (final Object trouble in [const SocketException('no route'), TimeoutException('too slow')]) {
        final translator = GoogleTranslator(send: (to, body) async => throw trouble);
        await expectLater(
          translator.translate('Hello'),
          throwsA(isA<TranslationFailure>().having((f) => f.message, 'message', 'No connection')),
        );
      }
    });

    test('says so when Google refuses or answers nonsense', () async {
      for (final reply in [(status: 429, body: 'slow down'), (status: 200, body: '<html>sorry</html>')]) {
        final translator = GoogleTranslator(send: (to, body) async => reply);
        await expectLater(
          translator.translate('Hello'),
          throwsA(isA<TranslationFailure>().having((f) => f.message, 'message', contains('not answering'))),
        );
      }
    });

    test('does not send more than Google takes', () async {
      var sent = 0;
      final translator = GoogleTranslator(
        send: (to, body) async {
          sent++;
          return (status: 200, body: answer('x'));
        },
      );
      await expectLater(translator.translate('a' * 5001), throwsA(isA<TranslationFailure>()));
      expect(sent, 0);
    });
  });
}
