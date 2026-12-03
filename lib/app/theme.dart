import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Leaf's colours, light and dark. The values come from the concept screens;
/// see "Design reference" in PLAN.md.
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

  static const light = LeafColors(
    background: Color(0xFFF5F6F4),
    surface: Color(0xFFFBFAF7),
    card: Color(0xFFFFFFFF),
    border: Color(0xFFDDE0DB),
    text: Color(0xFF1A1D1B),
    secondary: Color(0xFF515953),
    accent: Color(0xFF0E6B5B),
    selection: Color(0xFFCFE5DF),
  );

  static const dark = LeafColors(
    background: Color(0xFF121513),
    surface: Color(0xFF121513),
    card: Color(0xFF1B1F1D),
    border: Color(0xFF2A302C),
    text: Color(0xFFE8EBE7),
    secondary: Color(0xFFA3ABA5),
    accent: Color(0xFF5CC4AE),
    selection: Color(0xFF1F4A42),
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
    splashFactory: NoSplash.splashFactory,
    highlightColor: colors.border.withValues(alpha: 0.5),
  );
}
