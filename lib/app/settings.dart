import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'paths.dart';

enum ThemeChoice { system, light, dark }

/// The few things the reader can change. Kept on this device only.
class Settings extends ChangeNotifier {
  Settings(this._file) {
    try {
      final json = jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>;
      _theme = ThemeChoice.values.asNameMap()[json['theme']] ?? ThemeChoice.system;
      final size = (json['textSize'] as num?)?.toDouble();
      if (size != null && textSizes.contains(size)) _textSize = size;
    } on Object {
      // No settings yet, or unreadable ones: the defaults stand.
    }
  }

  /// The sizes the text can be set in, in logical pixels.
  static const textSizes = <double>[14, 15, 16, 17, 18, 19, 20, 22, 24, 26, 28];

  final File _file;
  var _theme = ThemeChoice.system;
  var _textSize = 18.0;

  ThemeChoice get theme => _theme;
  double get textSize => _textSize;

  bool get canGrow => _textSize < textSizes.last;
  bool get canShrink => _textSize > textSizes.first;

  set theme(ThemeChoice value) {
    if (value == _theme) return;
    _theme = value;
    _changed();
  }

  /// Moves the text one size up or down.
  void stepTextSize(int direction) {
    final next = (textSizes.indexOf(_textSize) + direction).clamp(0, textSizes.length - 1);
    if (textSizes[next] == _textSize) return;
    _textSize = textSizes[next];
    _changed();
  }

  void _changed() {
    notifyListeners();
    writeWhole(_file, jsonEncode({'theme': _theme.name, 'textSize': _textSize}));
  }
}
