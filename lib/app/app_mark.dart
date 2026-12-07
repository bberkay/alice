import 'package:flutter/widgets.dart';

/// The leaf of the app's icon, drawn in one colour: beside the name at the
/// top of the library.
///
/// A leaf on a short stem, with its midrib and three veins to each side cut
/// out of it. The owner chose a leaf (2026-12-07) after two feathers: the
/// app's first name was Leaf, and a leaf of a book is what it shows. The icon
/// has the same shapes (assets/icon/icon.svg and the phone's
/// ic_launcher_foreground.xml; a test holds the three together).
///
/// Its outline is made once, when it is first needed; drawing it afterwards
/// is two fills, and the library's header does not move, so it is not drawn
/// again as the covers scroll.
class AppMark extends StatelessWidget {
  const AppMark({super.key, required this.size, required this.color});

  /// The width and the height of the square it is drawn in.
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _MarkPainter(color)),
      ),
    );
  }
}

/// The blade of the leaf, with the midrib and the veins cut out of it as one
/// fine tree, on a grid of 100.
const markBlade =
    'M26.56 77.84 L23.61 74.2 L22.39 71.95 L21.57 70 L20.99 68.23 L20.57 66.58 L20.28 65.02 L20.09 '
    '63.53 L20 62.1 L19.98 60.72 L20.03 59.38 L20.15 58.09 L20.32 56.83 L20.55 55.6 L20.83 54.39 '
    'L21.15 53.22 L21.52 52.07 L21.94 50.95 L22.39 49.84 L22.88 48.76 L23.41 47.7 L23.98 46.66 L24.58 '
    '45.63 L25.21 44.62 L25.88 43.63 L26.58 42.66 L27.31 41.7 L28.07 40.75 L28.86 39.82 L29.68 38.91 '
    'L30.53 38 L31.4 37.11 L32.3 36.24 L33.23 35.37 L34.19 34.52 L35.17 33.68 L36.18 32.85 L37.21 '
    '32.03 L38.27 31.23 L39.35 30.43 L40.46 29.65 L41.59 28.88 L42.74 28.11 L43.92 27.36 L45.12 26.62 '
    'L46.34 25.89 L47.59 25.16 L48.86 24.45 L50.15 23.75 L51.46 23.06 L52.8 22.37 L54.16 21.7 L55.54 '
    '21.04 L56.94 20.38 L58.37 19.74 L59.82 19.1 L61.29 18.47 L62.78 17.86 L64.29 17.25 L65.82 16.65 '
    'L67.38 16.06 L68.96 15.49 L70.56 14.92 L72.18 14.36 L73.83 13.82 L75.5 13.28 L77.2 12.76 L78.91 '
    '12.25 L80.66 11.75 L82.43 11.27 L84.24 10.81 L86.08 10.37 L88 10 L87.81 12.03 L87.55 13.98 '
    'L87.26 15.89 L86.95 17.77 L86.63 19.61 L86.29 21.43 L85.93 23.21 L85.57 24.98 L85.19 26.71 '
    'L84.81 28.43 L84.41 30.11 L84 31.78 L83.58 33.42 L83.16 35.03 L82.72 36.63 L82.28 38.19 L81.82 '
    '39.74 L81.36 41.26 L80.88 42.76 L80.4 44.24 L79.91 45.69 L79.4 47.12 L78.89 48.52 L78.37 49.91 '
    'L77.84 51.26 L77.29 52.6 L76.74 53.91 L76.18 55.2 L75.6 56.46 L75.01 57.7 L74.42 58.91 L73.81 '
    '60.1 L73.19 61.27 L72.55 62.41 L71.91 63.52 L71.25 64.61 L70.58 65.68 L69.89 66.72 L69.19 67.73 '
    'L68.48 68.72 L67.75 69.67 L67 70.61 L66.24 71.51 L65.47 72.39 L64.67 73.24 L63.86 74.05 L63.02 '
    '74.84 L62.17 75.6 L61.3 76.33 L60.4 77.03 L59.49 77.7 L58.54 78.33 L57.58 78.93 L56.58 79.49 '
    'L55.56 80.02 L54.51 80.51 L53.42 80.96 L52.3 81.37 L51.14 81.73 L49.94 82.05 L48.69 82.32 L47.39 '
    '82.54 L46.04 82.7 L44.62 82.8 L43.12 82.84 L41.55 82.79 L39.87 82.64 L38.05 82.39 L36.07 81.98 '
    'L33.84 81.37 L31.17 80.4 Z M24.7 76.32 L26.05 74.76 L27.44 73.18 L28.86 71.56 L30.31 69.92 L31.8 '
    '68.26 L31.9 68.14 L29.16 49.15 L34.77 64.96 L33.32 66.56 L34.87 64.84 L36.46 63.1 L38.08 61.32 '
    'L39.73 59.52 L41.42 57.7 L43.15 55.84 L42.68 56.34 L41.17 36.11 L45.97 52.82 L44.9 53.96 L46.69 '
    '52.06 L48.52 50.13 L50.37 48.17 L52.27 46.18 L54.19 44.17 L56.15 42.13 L54.97 43.36 L57.45 24.54 '
    'L58.69 39.52 L58.15 40.07 L60.18 37.98 L62.25 35.87 L64.35 33.73 L66.49 31.56 L68.66 29.37 '
    'L70.87 27.16 L73.12 24.92 L75.41 22.67 L77.75 20.4 L80.19 18.17 L80.19 18.17 L78.07 20.71 L75.94 '
    '23.17 L73.82 25.58 L71.73 27.96 L69.66 30.31 L67.62 32.62 L65.62 34.91 L63.64 37.16 L61.7 39.38 '
    'L59.79 41.57 L57.91 43.74 L56.06 45.87 L57.78 43.88 L74.63 45.99 L54.37 47.84 L54.25 47.98 '
    'L52.46 50.05 L50.71 52.1 L49 54.12 L47.31 56.11 L45.66 58.07 L46.1 57.55 L64.85 62.43 L43.08 '
    '61.15 L44.04 60 L42.45 61.9 L40.9 63.78 L39.38 65.62 L37.89 67.44 L36.44 69.23 L35.02 70.99 '
    'L35.87 69.94 L53.19 74.48 L33.27 73.18 L33.63 72.72 L32.28 74.42 L30.96 76.1 L29.67 77.74 L28.42 '
    '79.36 Z';

/// The stem, with a round end.
const markStem =
    'M14.92 88.44 L15.95 87.07 L17.02 85.67 L18.12 84.25 L19.25 82.8 L20.42 81.32 L21.62 79.81 L22.85 '
    '78.28 L24.12 76.72 L25.42 75.13 L26.75 73.52 L30.75 76.84 L29.43 78.43 L28.15 80.01 L26.9 81.55 '
    'L25.68 83.06 L24.5 84.55 L23.34 86.01 L22.23 87.44 L21.14 88.84 L20.1 90.21 L19.08 91.56 L18.32 '
    '92.24 L17.37 92.57 L16.35 92.52 L15.44 92.08 L14.76 91.32 L14.43 90.37 L14.48 89.35 Z';

/// The square of the grid that the leaf fills.
const markBox = Rect.fromLTWH(9.2, 9.3, 84, 84);

/// Reads an outline written as "M x y L x y … Z", as often as it is there.
Path _outline(String data, {bool evenOdd = false}) {
  final path = Path();
  if (evenOdd) path.fillType = PathFillType.evenOdd;
  final words = RegExp(r'[MLZ]|-?\d*\.?\d+').allMatches(data).map((match) => match[0]!).toList();
  var at = 0;
  double number() => double.parse(words[at++]);
  while (at < words.length) {
    switch (words[at++]) {
      case 'M':
        final x = number(), y = number();
        path.moveTo(x, y);
      case 'L':
        final x = number(), y = number();
        path.lineTo(x, y);
      case 'Z':
        path.close();
    }
  }
  return path;
}

final _blade = _outline(markBlade, evenOdd: true);
final _stem = _outline(markStem);

/// The part of the grid that has ink on it.
Rect get markBounds => _blade.getBounds().expandToInclude(_stem.getBounds());

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas.scale(size.width / markBox.width, size.height / markBox.height);
    canvas.translate(-markBox.left, -markBox.top);
    canvas.drawPath(_blade, paint);
    canvas.drawPath(_stem, paint);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}
