import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app/diagnostics.dart';
import 'translation_cache.dart';
import 'translator.dart';

/// Follows what is selected in a book and finds its translation.
///
/// There is no button: selecting is asking. While a selection is still being
/// stretched nothing happens; the answer is looked for when the finger or
/// the mouse lets go, or after a short pause. What was translated before
/// comes from the book's own store, without a request; otherwise one request
/// is out at a time.
class Translating extends ChangeNotifier {
  Translating(this._translator, this._cache);

  static const _pause = Duration(milliseconds: 500);
  static final _space = RegExp(r'\s+');
  static final _letter = RegExp(r'\p{L}', unicode: true);

  final Translator _translator;
  final TranslationCache _cache;
  Timer? _due;
  var _asking = false;
  var _closed = false;

  /// The selected text, tidied, or null while nothing worth translating is
  /// selected.
  String? get selected => _selected;
  String? _selected;

  /// The translation of [selected], once there is one.
  Translation? get result => _result;
  Translation? _result;

  /// Why there is none, in one line.
  String? get failure => _failure;
  String? _failure;

  /// Says what is selected now. Null or empty text means nothing is.
  void select(String? text) {
    final tidy = text?.replaceAll(_space, ' ').trim();
    final wanted = tidy == null || !_letter.hasMatch(tidy) ? null : tidy;
    if (wanted == _selected) return;
    _due?.cancel();
    _selected = wanted;
    _failure = null;
    _result = null;
    if (wanted != null) _due = Timer(_pause, _ask);
    notifyListeners();
  }

  /// Says that the selection has stopped changing: the finger was lifted.
  void settle() {
    if (!(_due?.isActive ?? false)) return;
    _due!.cancel();
    _ask();
  }

  Future<void> _ask() async {
    final wanted = _selected;
    if (wanted == null || _result != null) return;
    final known = _cache.get(wanted);
    if (known != null) {
      _result = known;
      Diagnostics.log('TRANSLATED|0|${wanted.length}|kept');
      notifyListeners();
      return;
    }
    if (_asking) return;
    _asking = true;
    final watch = Stopwatch()..start();
    Translation? answer;
    String? failure;
    try {
      answer = await _translator.translate(wanted);
      _cache.put(wanted, answer);
    } on TranslationFailure catch (error) {
      failure = error.message;
    }
    _asking = false;
    Diagnostics.log('TRANSLATED|${watch.elapsedMilliseconds}|${wanted.length}|${failure ?? 'asked'}');
    if (_closed) return;
    if (_selected == wanted) {
      _result = answer;
      _failure = failure;
      notifyListeners();
    } else if (!(_due?.isActive ?? false)) {
      // Something else was selected meanwhile, and its pause is over.
      unawaited(_ask());
    }
  }

  @override
  void dispose() {
    _closed = true;
    _due?.cancel();
    super.dispose();
  }
}
