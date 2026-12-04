import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The one colour beside paper and ink, as in a book printed in two colours.
/// Three are drawn, for the owner to choose between.
enum Spot { rust, blue, burgundy }

/// The app's colours, light and dark: paper and ink, and one spot colour.
///
/// Warm page tones; ink for the words and for what is pressed; the spot
/// colour, the [accent], for the few things that should catch the eye: the
/// app's name, a link, a mark. There is no green: the owner did not like it
/// (2026-12-04). The colour on a screen comes from the books themselves:
/// the one being read lies on a ground the colour of its own cover (see
/// cover_colour.dart).
class LeafColors extends ThemeExtension<LeafColors> {
  const LeafColors({
    required this.background,
    required this.surface,
    required this.card,
    required this.border,
    required this.text,
    required this.secondary,
    required this.accent,
    required this.onAccent,
    required this.selection,
    required this.zone,
    required this.chrome,
    required this.trouble,
  });

  static LeafColors _light(Color accent, Color selection) => LeafColors(
    background: const Color(0xFFF3EFE6),
    surface: const Color(0xFFFAF7F0),
    card: const Color(0xFFFFFDF9),
    border: const Color(0xFFE2DACB),
    text: const Color(0xFF2B2723),
    secondary: const Color(0xFF6E665B),
    accent: accent,
    onAccent: const Color(0xFFFFFDF9),
    selection: selection,
    zone: const Color(0xFFE9E1D0),
    chrome: const Color(0xFFEBE4D4),
    trouble: const Color(0xFFB3261E),
  );

  static LeafColors _dark(Color accent, Color onAccent, Color selection) => LeafColors(
    background: const Color(0xFF171511),
    surface: const Color(0xFF1A1814),
    card: const Color(0xFF24211B),
    border: const Color(0xFF37322A),
    text: const Color(0xFFECE5D8),
    secondary: const Color(0xFFA79E90),
    accent: accent,
    onAccent: onAccent,
    selection: selection,
    zone: const Color(0xFF28241C),
    chrome: const Color(0xFF242019),
    trouble: const Color(0xFFF2B8B5),
  );

  // Made once: the text of a book is laid out afresh when its colours are
  // other colours, and must not be when they are the same ones again.
  static final light = {
    Spot.rust: _light(const Color(0xFFA8492B), const Color(0xFFF2DCCF)),
    Spot.blue: _light(const Color(0xFF2F3F73), const Color(0xFFD8DEF2)),
    Spot.burgundy: _light(const Color(0xFF7B2D3B), const Color(0xFFF0D7DC)),
  };

  static final dark = {
    Spot.rust: _dark(const Color(0xFFE7A482), const Color(0xFF2A1A12), const Color(0xFF4B3226)),
    Spot.blue: _dark(const Color(0xFFA9B6F0), const Color(0xFF141B36), const Color(0xFF2B3454)),
    Spot.burgundy: _dark(const Color(0xFFE6A4B0), const Color(0xFF2E1118), const Color(0xFF4A2A32)),
  };

  /// Behind the library and the settings.
  final Color background;

  /// Behind the text of a book.
  final Color surface;
  final Color card;
  final Color border;

  /// Ink: the words, and what is pressed.
  final Color text;
  final Color secondary;

  /// The spot colour, and what is written on it.
  final Color accent;
  final Color onAccent;

  /// Behind selected text.
  final Color selection;

  /// The ground under the book being read, where its cover has no colour of
  /// its own to give.
  final Color zone;

  /// The bars: over a book whose cover has no colour, at the top of the
  /// settings.
  final Color chrome;

  /// For saying that something has gone wrong.
  final Color trouble;

  static LeafColors of(BuildContext context) => Theme.of(context).extension<LeafColors>()!;

  @override
  LeafColors copyWith() => this;

  // The app changes between light and dark at once, never by degrees.
  @override
  LeafColors lerp(LeafColors? other, double t) => other == null || t < 0.5 ? this : other;
}

/// Corner radii: 10 on controls, 14 on cards.
const controlRadius = BorderRadius.all(Radius.circular(10));
const cardRadius = BorderRadius.all(Radius.circular(14));

/// Sets the phone's own bars to suit the screen between them. The one below
/// takes [color]. The one above is see-through: the screen draws under it,
/// in whatever colour it has there.
class SystemBars extends StatelessWidget {
  const SystemBars({super.key, required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final icons = dark ? Brightness.light : Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: const Color(0x00000000),
        statusBarIconBrightness: icons,
        systemNavigationBarColor: color,
        systemNavigationBarDividerColor: color,
        systemNavigationBarIconBrightness: icons,
      ),
      child: child,
    );
  }
}

/// A button for the one thing a card is there to do, filled with ink; or,
/// [quiet], for something beside it, with an edge only.
class LeafButton extends StatelessWidget {
  const LeafButton({super.key, required this.label, required this.onPressed, this.quiet = false, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final bool quiet;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    final off = onPressed == null;
    final ink = quiet ? (off ? colors.secondary : colors.text) : colors.background;
    return Material(
      color: quiet ? colors.card : colors.text.withValues(alpha: off ? 0.45 : 1),
      shape: RoundedRectangleBorder(
        borderRadius: controlRadius,
        side: quiet ? BorderSide(color: colors.border) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 18, color: ink), const SizedBox(width: 8)],
              Text(label, style: interface(14, ink, weight: 600)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A group of things on the settings page that belong together, on a ground
/// of their own, under a heading with a small picture in the spot colour.
class LeafCard extends StatelessWidget {
  const LeafCard({super.key, required this.heading, required this.icon, required this.children});

  final String heading;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: cardRadius,
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: colors.accent.withValues(alpha: 0.13), shape: BoxShape.circle),
                child: Icon(icon, size: 17, color: colors.accent),
              ),
              const SizedBox(width: 10),
              Text(heading, style: titleStyle(16.5, colors.text)),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

/// A few choices that exclude each other, side by side in one frame, the one
/// in force filled with ink.
class LeafSegments<T> extends StatelessWidget {
  const LeafSegments({super.key, required this.choices, required this.chosen, required this.onChosen});

  final List<(T, String)> choices;
  final T chosen;
  final ValueChanged<T> onChosen;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: colors.background, borderRadius: const BorderRadius.all(Radius.circular(12))),
      child: Row(
        children: [
          for (final (value, label) in choices)
            Expanded(
              child: Material(
                color: value == chosen ? colors.text : const Color(0x00000000),
                borderRadius: const BorderRadius.all(Radius.circular(9)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onChosen(value),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: interface(
                        14,
                        value == chosen ? colors.background : colors.text,
                        weight: value == chosen ? 600 : 500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The way to a new screen: it is simply there. On the phone the first frame
/// of a book is the costly one, so a fade would only hide that frame and show
/// the text one frame later.
Route<T> leafRoute<T>(WidgetBuilder builder) {
  return PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondary) => builder(context),
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
  );
}

/// A style in Inter, the interface font. Inter is a variable font, so the
/// weight has to be named as a variation for it to take effect everywhere.
TextStyle interface(double size, Color color, {int weight = 400, double? height}) {
  return TextStyle(
    fontFamily: 'Inter',
    fontSize: size,
    height: height,
    color: color,
    fontWeight: FontWeight.values[(weight ~/ 100) - 1],
    fontVariations: [FontVariation('wght', weight.toDouble()), FontVariation('opsz', size.clamp(14, 32))],
  );
}

/// A style for a title: a book's name, the app's own. Titles are set in the
/// reading face, Literata, and everything else in the interface's.
TextStyle titleStyle(double size, Color color, {int weight = 600, double? height, bool italic = false}) {
  return TextStyle(
    fontFamily: 'Literata',
    fontSize: size,
    height: height,
    color: color,
    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    fontWeight: weight >= 600 ? FontWeight.w700 : FontWeight.w400,
    // Literata is a variable font: weight and optical size are axes of it.
    fontVariations: [FontVariation('wght', weight.toDouble()), FontVariation('opsz', size.clamp(7, 72))],
  );
}

ThemeData leafTheme(Brightness brightness, [Spot spot = Spot.rust]) {
  final colors = (brightness == Brightness.dark ? LeafColors.dark : LeafColors.light)[spot]!;
  final scheme = ColorScheme.fromSeed(seedColor: colors.accent, brightness: brightness).copyWith(
    primary: colors.accent,
    surface: colors.card,
    onSurface: colors.text,
    onSurfaceVariant: colors.secondary,
    outline: colors.border,
    outlineVariant: colors.border,
  );
  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: colors.background,
    fontFamily: 'Inter',
    extensions: [colors],
    textTheme: TextTheme(
      bodyMedium: interface(14, colors.text),
      bodyLarge: interface(15, colors.text),
      titleMedium: interface(15, colors.text, weight: 600),
      labelLarge: interface(14, colors.text, weight: 500),
    ),
    textSelectionTheme: TextSelectionThemeData(
      selectionColor: colors.selection,
      selectionHandleColor: colors.accent,
      cursorColor: colors.accent,
    ),
    iconTheme: IconThemeData(color: colors.text, size: 22),
    dividerTheme: DividerThemeData(color: colors.border, thickness: 1, space: 1),
    // What the app has to say in passing, in its own colours.
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: colors.text,
      contentTextStyle: interface(14, colors.background, height: 1.4),
      shape: const RoundedRectangleBorder(borderRadius: controlRadius),
      elevation: 3,
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: colors.border.withValues(alpha: 0.5),
  );
}
