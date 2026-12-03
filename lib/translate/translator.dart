import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Other words that a single word can stand for, of one kind: nouns, verbs.
typedef Meanings = ({String kind, List<String> words});

/// What a piece of text says in the other language.
class Translation {
  const Translation(this.text, {this.meanings = const []});

  factory Translation.fromJson(Map<String, dynamic> json) {
    return Translation(
      json['t'] as String,
      meanings: [
        for (final entry in json['m'] as List<dynamic>? ?? const [])
          (kind: (entry as List<dynamic>)[0] as String, words: [...(entry[1] as List<dynamic>).cast<String>()]),
      ],
    );
  }

  final String text;

  /// For a single word, when the translator knows any.
  final List<Meanings> meanings;

  Map<String, Object?> toJson() => {
    't': text,
    if (meanings.isNotEmpty)
      'm': [
        for (final entry in meanings) [entry.kind, entry.words],
      ],
  };
}

/// Why there is no translation, in one line for the reader.
class TranslationFailure implements Exception {
  const TranslationFailure(this.message);

  static const noConnection = TranslationFailure('No connection');
  static const refused = TranslationFailure('The translator is not answering right now');
  static const tooLong = TranslationFailure('That is too much to translate at once');

  final String message;

  @override
  String toString() => message;
}

/// Something that translates. There is one, Google's; it sits behind this so
/// that another can take its place without the rest of the app noticing.
abstract class Translator {
  /// Throws [TranslationFailure] when there is no translation to be had.
  Future<Translation> translate(String text);
}

/// Sends a form to an address and returns what came back.
typedef Sender = Future<({int status, String body})> Function(Uri address, String form);

/// Google Translate, through the address its own browser add-on uses. It
/// needs no key and no account; it is not an official service, and may stop
/// answering one day.
class GoogleTranslator implements Translator {
  GoogleTranslator({this.into = 'tr', this.otherwise = 'en', Sender? send}) : _send = send ?? _post;

  /// As much as Google takes in one go.
  static const longest = 5000;

  /// The language the reader wants things in.
  final String into;

  /// The language to use for text that is in [into] already.
  final String otherwise;
  final Sender _send;

  @override
  Future<Translation> translate(String text) async {
    if (text.length > longest) throw TranslationFailure.tooLong;
    final first = await _ask(text, into);
    if (first.from != into) return first.translation;
    return (await _ask(text, otherwise)).translation;
  }

  Future<({Translation translation, String? from})> _ask(String text, String language) async {
    final address = Uri.https('translate.googleapis.com', '/translate_a/single', {
      'client': 'gtx',
      'sl': 'auto',
      'tl': language,
      'hl': language,
      'dj': '1',
      // The translation, and for single words their other meanings.
      'dt': ['t', 'bd'],
    });
    final ({int status, String body}) answer;
    try {
      answer = await _send(address, 'q=${Uri.encodeQueryComponent(text)}').timeout(const Duration(seconds: 10));
    } on TimeoutException {
      throw TranslationFailure.noConnection;
    } on IOException {
      throw TranslationFailure.noConnection;
    }
    if (answer.status != 200) throw TranslationFailure.refused;
    try {
      return parseGoogle(jsonDecode(answer.body) as Map<String, dynamic>);
    } on Object {
      throw TranslationFailure.refused;
    }
  }

  static final _client = HttpClient()..connectionTimeout = const Duration(seconds: 6);

  static Future<({int status, String body})> _post(Uri address, String form) async {
    final request = await _client.postUrl(address);
    request.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
    request.write(form);
    final response = await request.close();
    return (status: response.statusCode, body: await response.transform(utf8.decoder).join());
  }
}

/// Reads Google's answer: the translation, the other meanings of a single
/// word, and the language the text was in.
({Translation translation, String? from}) parseGoogle(Map<String, dynamic> json) {
  final text = [
    for (final sentence in json['sentences'] as List<dynamic>? ?? const [])
      if (sentence is Map && sentence['trans'] is String) sentence['trans'] as String,
  ].join().trim();
  if (text.isEmpty) throw const FormatException('no translation in the answer');
  final meanings = <Meanings>[];
  for (final entry in json['dict'] as List<dynamic>? ?? const []) {
    if (entry is! Map || entry['terms'] is! List) continue;
    // The few likeliest, without the word already given as the translation.
    final words = [
      for (final word in (entry['terms'] as List<dynamic>).whereType<String>())
        if (word.toLowerCase() != text.toLowerCase()) word,
    ].take(5).toList();
    if (words.isNotEmpty && meanings.length < 3) meanings.add((kind: entry['pos'] as String? ?? '', words: words));
  }
  return (translation: Translation(text, meanings: meanings), from: json['src'] as String?);
}
