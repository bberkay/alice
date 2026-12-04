/// The little of a book's CSS that Feather honours.
///
/// Many EPUBs mark emphasis only through classes, such as a span with the
/// class "calibre5", so the stylesheet has to be read to know that the span is
/// italic. Feather takes a handful of meanings from it (italic, bold, centred,
/// set in, small, raised, hidden) and ignores everything else: fonts, colours,
/// spacing.
library;

import '../book/model.dart';

/// What one rule, or several merged, says about an element.
class Hint {
  const Hint({this.set = 0, this.clear = 0, this.alignment, this.indent = false, this.hidden = false});

  static const none = Hint();

  /// [SpanStyle] bits to switch on, and to switch off.
  final int set;
  final int clear;
  final TextAlignment? alignment;
  final bool indent;
  final bool hidden;

  bool get isNone => set == 0 && clear == 0 && alignment == null && !indent && !hidden;

  /// This hint with [later] applied on top of it.
  Hint merge(Hint later) {
    if (later.isNone) return this;
    if (isNone) return later;
    return Hint(
      set: (set & ~later.clear) | later.set,
      clear: (clear & ~later.set) | later.clear,
      alignment: later.alignment ?? alignment,
      indent: indent || later.indent,
      hidden: hidden || later.hidden,
    );
  }

  int apply(int style) => (style & ~clear) | set;
}

class StyleHints {
  StyleHints._(this._rules);

  /// Reads one or more stylesheets, later rules winning over earlier ones.
  factory StyleHints.parse(String css) {
    final rules = <String, Hint>{};
    _readRules(css.replaceAll(_comment, ''), rules);
    return StyleHints._(rules);
  }

  static final empty = StyleHints._(const {});

  static final _comment = RegExp(r'/\*.*?\*/', dotAll: true);
  static final _simple = RegExp(r'^([a-z][a-z0-9]*)?(\.[\w-]+)?$');
  static final _combinator = RegExp(r'[\s>+~]+');
  static final _number = RegExp(r'^(-?\d*\.?\d+)(em|rem|ex|%|px|pt)?$');
  static final _spaces = RegExp(r'\s+');

  /// Hints by selector: "p", ".italic" or "span.italic".
  final Map<String, Hint> _rules;

  bool get isEmpty => _rules.isEmpty;

  Hint lookup(String tag, Iterable<String> classes) {
    var hint = _rules[tag] ?? Hint.none;
    for (final name in classes) {
      final byClass = _rules['.$name'];
      if (byClass != null) hint = hint.merge(byClass);
      final byBoth = _rules['$tag.$name'];
      if (byBoth != null) hint = hint.merge(byBoth);
    }
    return hint;
  }

  static void _readRules(String css, Map<String, Hint> rules) {
    var position = 0;
    while (true) {
      final open = css.indexOf('{', position);
      if (open < 0) return;
      var depth = 1;
      var close = open + 1;
      while (close < css.length && depth > 0) {
        final char = css.codeUnitAt(close);
        if (char == 0x7B) depth++;
        if (char == 0x7D) depth--;
        close++;
      }
      // An at-rule without a body, such as @charset, ends at a semicolon.
      final selector = css.substring(position, open).split(';').last.trim();
      final body = css.substring(open + 1, depth == 0 ? close - 1 : close);
      position = close;
      if (selector.startsWith('@')) {
        if (selector.startsWith('@media') || selector.startsWith('@supports')) _readRules(body, rules);
        continue;
      }
      final hint = declarations(body);
      if (hint.isNone) continue;
      for (final part in selector.split(',')) {
        final key = _key(part.trim().toLowerCase());
        if (key != null) rules[key] = (rules[key] ?? Hint.none).merge(hint);
      }
    }
  }

  /// The selector as a lookup key, or null if Feather cannot apply it safely.
  static String? _key(String selector) {
    if (selector.isEmpty || selector.contains(':') || selector.contains('[') || selector.contains('#')) return null;
    final compounds = selector.split(_combinator);
    final last = compounds.last;
    final match = _simple.firstMatch(last);
    if (match == null || last.isEmpty) return null;
    final hasClass = match.group(2) != null;
    // "div.notes p" would otherwise restyle every paragraph in the book.
    if (compounds.length > 1 && !hasClass) return null;
    // The page's own base style is not emphasis.
    if (last == 'body' || last == 'html') return null;
    return last;
  }

  /// Reads the declarations of one rule, or of a style attribute.
  static Hint declarations(String text) {
    var set = 0;
    var clear = 0;
    TextAlignment? alignment;
    var indent = false;
    var hidden = false;
    for (final declaration in text.split(';')) {
      final colon = declaration.indexOf(':');
      if (colon < 0) continue;
      final property = declaration.substring(0, colon).trim().toLowerCase();
      final value = declaration.substring(colon + 1).replaceAll('!important', '').trim().toLowerCase();
      switch (property) {
        case 'font-style':
          if (value == 'italic' || value == 'oblique') {
            set |= SpanStyle.italic;
          } else if (value == 'normal') {
            clear |= SpanStyle.italic;
          }
        case 'font-weight':
          final weight = int.tryParse(value);
          if (value == 'bold' || value == 'bolder' || (weight != null && weight >= 600)) {
            set |= SpanStyle.bold;
          } else if (value == 'normal' || value == 'lighter' || weight != null) {
            clear |= SpanStyle.bold;
          }
        case 'text-align':
          alignment = switch (value) {
            'center' => TextAlignment.center,
            'right' || 'end' => TextAlignment.end,
            'left' || 'start' || 'justify' => TextAlignment.start,
            _ => alignment,
          };
        case 'vertical-align':
          if (value == 'super') set |= SpanStyle.superscript;
          if (value == 'sub') set |= SpanStyle.subscript;
        case 'display':
          if (value == 'none') hidden = true;
        case 'visibility':
          if (value == 'hidden') hidden = true;
        case 'font-size':
          if (_isSmall(value)) set |= SpanStyle.small;
        case 'font-variant' || 'font-variant-caps':
          if (value.contains('small-caps')) set |= SpanStyle.smallCaps;
        case 'text-decoration' || 'text-decoration-line':
          if (value.contains('underline')) set |= SpanStyle.underline;
        case 'margin-left' || 'padding-left':
          if (_isIndent(value)) indent = true;
        case 'margin' || 'padding':
          final parts = value.split(_spaces);
          final left = switch (parts.length) {
            4 => parts[3],
            2 || 3 => parts[1],
            _ => parts[0],
          };
          if (_isIndent(left)) indent = true;
      }
    }
    // A raised or lowered span is drawn small anyway.
    if (set & (SpanStyle.superscript | SpanStyle.subscript) != 0) set &= ~SpanStyle.small;
    return Hint(set: set, clear: clear, alignment: alignment, indent: indent, hidden: hidden);
  }

  static bool _isSmall(String value) {
    if (value == 'smaller' || value == 'small' || value == 'x-small' || value == 'xx-small') return true;
    final match = _number.firstMatch(value);
    if (match == null) return false;
    final amount = double.parse(match.group(1)!);
    return switch (match.group(2)) {
      'em' || 'rem' => amount < 0.9,
      '%' => amount < 90,
      _ => false,
    };
  }

  static bool _isIndent(String value) {
    final match = _number.firstMatch(value);
    if (match == null) return false;
    final amount = double.parse(match.group(1)!);
    return switch (match.group(2)) {
      'em' || 'rem' => amount >= 1.5,
      '%' => amount >= 5,
      'px' => amount >= 24,
      'pt' => amount >= 18,
      _ => false,
    };
  }
}
