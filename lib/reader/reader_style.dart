import 'package:flutter/painting.dart';

import '../app/theme.dart';
import '../book/model.dart';

/// How the text of a book is set, for one text size and one set of colours.
class ReaderStyle {
  ReaderStyle({required this.size, required this.colors});

  /// The widest the column of text gets, on a wide window.
  static const maxColumnWidth = 730.0;

  static const _superscriptDigits = '⁰¹²³⁴⁵⁶⁷⁸⁹';
  static final _digits = RegExp(r'^\d+$');

  /// The size of body text in logical pixels.
  final double size;
  final AliceColors colors;

  double get paragraphGap => size * 0.85;
  double get indentStep => size * 1.5;
  double get markerWidth => size * 1.5;

  late final TextStyle body = _literata(size);

  TextStyle _literata(double fontSize, {int weight = 400, double height = 1.65, bool italic = false, Color? color}) {
    return TextStyle(
      fontFamily: 'Literata',
      fontSize: fontSize,
      height: height,
      color: color ?? colors.text,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      fontWeight: weight >= 600 ? FontWeight.w700 : FontWeight.w400,
      // Literata is a variable font: weight and optical size are axes of it.
      fontVariations: [FontVariation('wght', weight.toDouble()), FontVariation('opsz', fontSize.clamp(7, 72))],
    );
  }

  TextStyle forBlock(TextBlock block) {
    return switch (block.kind) {
      TextKind.heading => _literata(size * _headingScale(block.level), weight: 600, height: 1.25),
      TextKind.tableRow => _literata(size * 0.9, height: 1.5),
      TextKind.preformatted => TextStyle(
        fontFamily: 'monospace',
        fontSize: size * 0.85,
        height: 1.5,
        color: colors.text,
      ),
      TextKind.paragraph || TextKind.listItem => body,
    };
  }

  static double _headingScale(int level) => switch (level) {
    1 => 1.7,
    2 => 1.4,
    3 => 1.2,
    _ => 1.05,
  };

  /// The text to draw for [span]. Raised numbers become superscript digits,
  /// which every line height survives; the length stays the same.
  String textOf(Span span) {
    if (!span.has(SpanStyle.superscript) || !_digits.hasMatch(span.text)) return span.text;
    return String.fromCharCodes(span.text.codeUnits.map((unit) => _superscriptDigits.codeUnitAt(unit - 0x30)));
  }

  /// The style of [span] within a block set in [base], or null if it is plain.
  TextStyle? forSpan(Span span, TextStyle base) {
    if (span.style == 0 && span.link == null) return null;
    final baseSize = base.fontSize ?? size;
    var fontSize = baseSize;
    final features = <FontFeature>[];
    if (span.has(SpanStyle.small)) fontSize = baseSize * 0.85;
    if (span.has(SpanStyle.superscript) && !_digits.hasMatch(span.text)) {
      fontSize = baseSize * 0.75;
      features.add(const FontFeature.superscripts());
    }
    if (span.has(SpanStyle.subscript)) {
      fontSize = baseSize * 0.75;
      features.add(const FontFeature.subscripts());
    }
    if (span.has(SpanStyle.smallCaps)) features.add(const FontFeature.enable('smcp'));
    final bold = span.has(SpanStyle.bold) || base.fontWeight == FontWeight.w700;
    final code = span.has(SpanStyle.code);
    return TextStyle(
      fontFamily: code ? 'monospace' : null,
      fontSize: fontSize == baseSize ? null : fontSize,
      fontStyle: span.has(SpanStyle.italic) ? FontStyle.italic : null,
      fontWeight: span.has(SpanStyle.bold) ? FontWeight.w700 : null,
      fontVariations: code
          ? null
          : [FontVariation('wght', bold ? 700 : 400), FontVariation('opsz', fontSize.clamp(7, 72))],
      fontFeatures: features.isEmpty ? null : features,
      decoration: span.has(SpanStyle.underline) ? TextDecoration.underline : null,
      color: span.link == null ? null : colors.accent,
    );
  }

  @override
  bool operator ==(Object other) => other is ReaderStyle && other.size == size && identical(other.colors, colors);

  @override
  int get hashCode => Object.hash(size, colors);
}
