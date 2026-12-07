import 'dart:async';

import 'package:alice/translate/translator.dart';

/// A translator for tests: it answers with the text and " in Turkish", remembers what it
/// was asked, and can be told to take its time, to fail, or to wait until
/// told to answer.
class FakeTranslator implements Translator {
  final asked = <String>[];
  Duration delay = Duration.zero;
  TranslationFailure? failure;
  List<Meanings> meanings = const [];

  /// What to answer instead, for pictures that should look like the real thing.
  String Function(String text)? says;

  /// While set, no question is answered before [release] is called.
  Completer<void>? hold;

  void release() {
    hold?.complete();
    hold = null;
  }

  @override
  Future<Translation> translate(String text) async {
    asked.add(text);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    await hold?.future;
    final failure = this.failure;
    if (failure != null) throw failure;
    return Translation(says?.call(text) ?? '$text in Turkish', meanings: meanings);
  }
}
