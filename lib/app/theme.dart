import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The app's colours, light and dark: paper and ink. Warm page tones, a quiet
/// green for what can be pressed. The owner chose this look over a cooler,
/// flatter one on 2026-12-04; see "Design reference" in PLAN.md.
///
/// The page is not all one colour. What matters most on a screen stands on a
/// ground of its own, the [zone]; the bars are [chrome]; what comes up over
/// the page is a [sheet]. For now there are two strengths of this, a quiet
/// one and a bold one, for the owner to choose between.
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
    required this.onZone,
    required this.onZoneMuted,
    required this.chrome,
    required this.onChrome,
    required this.onChromeMuted,
    required this.sheet,
    this.spread = false,
  });

  static const light = LeafColors(
    background: Color(0xFFF3EFE6),
    surface: Color(0xFFFAF7F0),
    card: Color(0xFFFFFDF9),
    border: Color(0xFFE2DACB),
    text: Color(0xFF2B2723),
    secondary: Color(0xFF6E665B),
    accent: Color(0xFF2F5D50),
    onAccent: Color(0xFFFAF7F0),
    selection: Color(0xFFD7E5DB),
    zone: Color(0xFFDFE8DC),
    onZone: Color(0xFF26302A),
    onZoneMuted: Color(0xFF5A685E),
    chrome: Color(0xFFEBE4D4),
    onChrome: Color(0xFF2B2723),
    onChromeMuted: Color(0xFF6E665B),
    sheet: Color(0xFFEAF0E6),
  );

  static const dark = LeafColors(
    background: Color(0xFF171511),
    surface: Color(0xFF1A1814),
    card: Color(0xFF24211B),
    border: Color(0xFF37322A),
    text: Color(0xFFECE5D8),
    secondary: Color(0xFFA79E90),
    accent: Color(0xFF9CCFB4),
    onAccent: Color(0xFF15241D),
    selection: Color(0xFF2B4339),
    zone: Color(0xFF222D27),
    onZone: Color(0xFFECE5D8),
    onZoneMuted: Color(0xFFA3AFA6),
    chrome: Color(0xFF242019),
    onChrome: Color(0xFFECE5D8),
    onChromeMuted: Color(0xFFA79E90),
    sheet: Color(0xFF222A25),
  );

  /// The bold strength: the zone and the bars are the green itself, with the
  /// page's colour for ink, and the zone spreads across the top of the
  /// screen instead of lying on the page as a card.
  static const boldLight = LeafColors(
    background: Color(0xFFF3EFE6),
    surface: Color(0xFFFAF7F0),
    card: Color(0xFFFFFDF9),
    border: Color(0xFFE2DACB),
    text: Color(0xFF2B2723),
    secondary: Color(0xFF6E665B),
    accent: Color(0xFF2F5D50),
    onAccent: Color(0xFFFAF7F0),
    selection: Color(0xFFD7E5DB),
    zone: Color(0xFF2F5D50),
    onZone: Color(0xFFFAF7F0),
    onZoneMuted: Color(0xFFBDD2C6),
    chrome: Color(0xFF2F5D50),
    onChrome: Color(0xFFFAF7F0),
    onChromeMuted: Color(0xFFBDD2C6),
    sheet: Color(0xFFEAF0E6),
    spread: true,
  );

  static const boldDark = LeafColors(
    background: Color(0xFF171511),
    surface: Color(0xFF1A1814),
    card: Color(0xFF24211B),
    border: Color(0xFF37322A),
    text: Color(0xFFECE5D8),
    secondary: Color(0xFFA79E90),
    accent: Color(0xFF9CCFB4),
    onAccent: Color(0xFF15241D),
    selection: Color(0xFF2B4339),
    zone: Color(0xFF21372E),
    onZone: Color(0xFFECE5D8),
    onZoneMuted: Color(0xFFA3B8AC),
    chrome: Color(0xFF21372E),
    onChrome: Color(0xFFECE5D8),
    onChromeMuted: Color(0xFFA3B8AC),
    sheet: Color(0xFF222A25),
    spread: true,
  );

  /// Behind the library and the settings.
  final Color background;

  /// Behind the text of a book.
  final Color surface;
  final Color card;
  final Color border;
  final Color text;
  final Color secondary;
  final Color accent;

  /// What is written on the accent, as on a button filled with it.
  final Color onAccent;

  /// Behind selected text.
  final Color selection;

  /// The ground under what matters most on a screen, such as the book being
  /// read, with the two inks that are written on it.
  final Color zone;
  final Color onZone;
  final Color onZoneMuted;

  /// The bars: over a book, at the top of the settings.
  final Color chrome;
  final Color onChrome;
  final Color onChromeMuted;

  /// What comes up over the page: a translation.
  final Color sheet;

  /// Whether the zone spreads across the top of the screen, bar and all, or
  /// lies on the page as a card.
  final bool spread;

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
/// and says with [darkTop] whether what it draws there is dark, so that the
/// clock and the rest are written in light.
class SystemBars extends StatelessWidget {
  const SystemBars({super.key, required this.color, this.darkTop, required this.child});

  final Color color;
  final bool? darkTop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final icons = dark ? Brightness.light : Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: const Color(0x00000000),
        statusBarIconBrightness: darkTop ?? dark ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: color,
        systemNavigationBarDividerColor: color,
        systemNavigationBarIconBrightness: icons,
      ),
      child: child,
    );
  }
}

/// A button for the one thing a card is there to do, filled with the accent;
/// or, [quiet], for something beside it, with an edge only.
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
    final ink = quiet ? (off ? colors.secondary : colors.text) : colors.onAccent;
    return Material(
      color: quiet ? colors.card : colors.accent.withValues(alpha: off ? 0.5 : 1),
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
/// of their own, under a heading.
class LeafCard extends StatelessWidget {
  const LeafCard({super.key, required this.heading, required this.children});

  final String heading;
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
          Text(heading, style: titleStyle(16.5, colors.text)),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

/// A few choices that exclude each other, side by side in one frame, the one
/// in force filled with the accent.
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
                color: value == chosen ? colors.accent : const Color(0x00000000),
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
                        value == chosen ? colors.onAccent : colors.text,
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

ThemeData leafTheme(Brightness brightness, {bool bold = false}) {
  final dark = brightness == Brightness.dark;
  final colors = bold
      ? (dark ? LeafColors.boldDark : LeafColors.boldLight)
      : (dark ? LeafColors.dark : LeafColors.light);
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
