import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The app's colours, light and dark: paper and ink, and one spot colour.
///
/// Warm page tones; ink for the words and for what is pressed; the spot
/// colour, the [accent], a ruby, for the few things that should catch the
/// eye: the app's name, a link, a mark. It is the look of a book printed in
/// two colours. Before the ruby there was a green, which the owner came to
/// dislike, and then a rust, which on warm paper looked too much like
/// Claude's own app (2026-12-05).
///
/// The paper leans towards the ruby: a blush, where it was a cream. Cream
/// and ruby side by side looked like two palettes, the owner found.
///
/// Since the spot colour is a red, what has gone wrong is said in amber.
///
/// The colour on a screen comes from the books themselves:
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
    required this.zoneDeep,
    required this.chrome,
    required this.trouble,
  });

  static const light = LeafColors(
    background: Color(0xFFF6EBE9),
    surface: Color(0xFFFBF6F5),
    card: Color(0xFFFFFCFB),
    border: Color(0xFFE8D7D4),
    text: Color(0xFF2C2124),
    secondary: Color(0xFF705D5C),
    accent: Color(0xFFA4133C),
    onAccent: Color(0xFFFFFCFB),
    selection: Color(0xFFF4D5DC),
    zone: Color(0xFFEFDCDA),
    zoneDeep: Color(0xFFE8C4C9),
    chrome: Color(0xFFF0E0DE),
    trouble: Color(0xFF9A5B00),
  );

  static const dark = LeafColors(
    background: Color(0xFF171112),
    surface: Color(0xFF1A1415),
    card: Color(0xFF261E1F),
    border: Color(0xFF3B2E31),
    text: Color(0xFFEFE3E1),
    secondary: Color(0xFFAC9B9A),
    accent: Color(0xFFEC5E7A),
    onAccent: Color(0xFF2B0F17),
    selection: Color(0xFF4D2431),
    zone: Color(0xFF2F2225),
    zoneDeep: Color(0xFF24171B),
    chrome: Color(0xFF251C1E),
    trouble: Color(0xFFEDB458),
  );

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
  /// its own to give: from [zone] at the top left to [zoneDeep].
  final Color zone;
  final Color zoneDeep;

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

ThemeData leafTheme(Brightness brightness) {
  final colors = brightness == Brightness.dark ? LeafColors.dark : LeafColors.light;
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
