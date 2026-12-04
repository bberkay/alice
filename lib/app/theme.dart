import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The whole of a design: its colours, light and dark, and the few choices of
/// shape and type that set it apart.
///
/// There are two for now, drawn for the owner to choose between. The one that
/// is not chosen goes.
class Look extends ThemeExtension<Look> {
  const Look({
    required this.name,
    required this.light,
    required this.dark,
    required this.serif,
    required this.coverRadius,
    required this.coverShadow,
    required this.plates,
  });

  /// Paper and ink: warm page tones, titles in the reading face, covers that
  /// lie on the page like books and cast a soft shadow.
  static const paper = Look(
    name: 'paper',
    light: LeafColors(
      background: Color(0xFFF3EFE6),
      surface: Color(0xFFFAF7F0),
      card: Color(0xFFFFFDF9),
      border: Color(0xFFE2DACB),
      text: Color(0xFF2B2723),
      secondary: Color(0xFF6E665B),
      accent: Color(0xFF2F5D50),
      selection: Color(0xFFD7E5DB),
    ),
    dark: LeafColors(
      background: Color(0xFF171511),
      surface: Color(0xFF1A1814),
      card: Color(0xFF24211B),
      border: Color(0xFF37322A),
      text: Color(0xFFECE5D8),
      secondary: Color(0xFFA79E90),
      accent: Color(0xFF9CCFB4),
      selection: Color(0xFF2B4339),
    ),
    serif: true,
    coverRadius: 3,
    coverShadow: true,
    plates: [
      Color(0xFF2F4F45),
      Color(0xFF6B2F2B),
      Color(0xFF2C3B57),
      Color(0xFF7A5C2A),
      Color(0xFF4A3350),
      Color(0xFF3C4A4E),
    ],
  );

  /// Clean and modern: cool, crisp, flat covers with a fine edge, the
  /// interface's own face everywhere but in the book, one strong accent.
  static const modern = Look(
    name: 'modern',
    light: LeafColors(
      background: Color(0xFFF6F7F8),
      surface: Color(0xFFFFFFFF),
      card: Color(0xFFFFFFFF),
      border: Color(0xFFE2E5E8),
      text: Color(0xFF101314),
      secondary: Color(0xFF5B6367),
      accent: Color(0xFF0A8F6C),
      selection: Color(0xFFC9EEE2),
    ),
    dark: LeafColors(
      background: Color(0xFF0D0F10),
      surface: Color(0xFF0D0F10),
      card: Color(0xFF181B1D),
      border: Color(0xFF272B2E),
      text: Color(0xFFF2F4F5),
      secondary: Color(0xFF99A1A6),
      accent: Color(0xFF3FD6A8),
      selection: Color(0xFF15473A),
    ),
    serif: false,
    coverRadius: 10,
    coverShadow: false,
    plates: [],
  );

  final String name;
  final LeafColors light;
  final LeafColors dark;

  /// Whether titles are set in the reading face rather than the interface's.
  final bool serif;
  final double coverRadius;

  /// Whether covers cast a soft shadow, or have a fine edge instead.
  final bool coverShadow;

  /// The colours of the covers drawn for books that have none; the book
  /// picks one. Where there are none, such a cover is a plain card.
  final List<Color> plates;

  static Look of(BuildContext context) => Theme.of(context).extension<Look>()!;

  @override
  Look copyWith() => this;

  @override
  Look lerp(Look? other, double t) => this;
}

/// The app's colours, light or dark, in one of its looks.
class LeafColors extends ThemeExtension<LeafColors> {
  const LeafColors({
    required this.background,
    required this.surface,
    required this.card,
    required this.border,
    required this.text,
    required this.secondary,
    required this.accent,
    required this.selection,
  });

  /// Behind the library and the settings.
  final Color background;

  /// Behind the text of a book.
  final Color surface;
  final Color card;
  final Color border;
  final Color text;
  final Color secondary;
  final Color accent;

  /// Behind selected text.
  final Color selection;

  static LeafColors of(BuildContext context) => Theme.of(context).extension<LeafColors>()!;

  @override
  LeafColors copyWith() => this;

  @override
  LeafColors lerp(LeafColors? other, double t) {
    if (other == null) return this;
    return LeafColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      card: Color.lerp(card, other.card, t)!,
      border: Color.lerp(border, other.border, t)!,
      text: Color.lerp(text, other.text, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      selection: Color.lerp(selection, other.selection, t)!,
    );
  }
}

/// Corner radii: 10 on controls, 14 on cards.
const controlRadius = BorderRadius.all(Radius.circular(10));
const cardRadius = BorderRadius.all(Radius.circular(14));

/// Gives the phone's own bars, above and below the app, the colour of the page
/// between them.
class SystemBars extends StatelessWidget {
  const SystemBars({super.key, required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final icons = Theme.of(context).brightness == Brightness.dark ? Brightness.light : Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: color,
        statusBarIconBrightness: icons,
        systemNavigationBarColor: color,
        systemNavigationBarDividerColor: color,
        systemNavigationBarIconBrightness: icons,
      ),
      child: child,
    );
  }
}

/// One of the few things there are to choose on the settings page. The one
/// that is in force, among several that exclude each other, is [selected].
class LeafChoice extends StatelessWidget {
  const LeafChoice({super.key, required this.label, required this.onPressed, this.selected = false});

  final String label;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    return Material(
      color: selected ? colors.selection : colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: controlRadius,
        side: BorderSide(color: selected ? colors.accent : colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Text(
            label,
            style: interface(14, onPressed == null ? colors.secondary : colors.text, weight: selected ? 600 : 500),
          ),
        ),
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

/// A style for a title: a book's name, the app's own. In the reading face or
/// in the interface's, as the look has it.
TextStyle titleStyle(Look look, double size, Color color, {int weight = 600, double? height, bool italic = false}) {
  if (!look.serif) {
    return interface(size, color, weight: (weight + 100).clamp(400, 800), height: height).copyWith(letterSpacing: -0.2);
  }
  return TextStyle(
    fontFamily: 'Literata',
    fontSize: size,
    height: height,
    color: color,
    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    fontWeight: weight >= 600 ? FontWeight.w700 : FontWeight.w400,
    fontVariations: [FontVariation('wght', weight.toDouble()), FontVariation('opsz', size.clamp(7, 72))],
  );
}

ThemeData leafTheme(Brightness brightness, [Look look = Look.paper]) {
  final colors = brightness == Brightness.dark ? look.dark : look.light;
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
    extensions: [colors, look],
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
