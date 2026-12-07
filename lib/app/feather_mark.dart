import 'package:flutter/widgets.dart';

/// A feather, drawn in one colour: beside the name at the top of the library.
///
/// It is a quill feather: a slim vane on a curved shaft, split between its
/// barbs, with the bare quill below. The feather of the app's icon was here
/// first; small and in one colour it looked like a leaf, the owner found
/// (2026-12-07), so this one was drawn for the place, with splits wide
/// enough to show at 24 pixels. The icon still has the first one
/// (assets/icon/feather.svg).
///
/// Its outline is made once, when it is first needed; drawing it afterwards
/// is two fills, and the library's header does not move, so it is not drawn
/// again as the covers scroll.
class FeatherMark extends StatelessWidget {
  const FeatherMark({super.key, required this.size, required this.color});

  /// The width and the height of the square it is drawn in.
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _FeatherPainter(color)),
      ),
    );
  }
}

/// The vane, with the shaft cut out of it as a fine line, on a grid of 100.
const featherVane =
    'M29.02 76.22 L27.22 73.13 L26.87 71.25 L26.8 69.59 L26.89 68.05 L27.1 66.59 L27.4 65.19 L27.76 '
    '63.83 L28.19 62.5 L28.67 61.21 L29.19 59.94 L29.76 58.7 L30.37 57.47 L31.02 56.26 L31.69 55.06 '
    'L32.41 53.87 L33.15 52.7 L33.92 51.54 L34.72 50.39 L35.55 49.24 L36.41 48.11 L37.29 46.98 L38.19 '
    '45.86 L39.12 44.75 L40.08 43.64 L41.06 42.54 L42.06 41.44 L43.08 40.35 L44.13 39.27 L45.2 38.19 '
    'L46.29 37.11 L47.4 36.04 L48.53 34.97 L49.69 33.91 L50.86 32.85 L51.64 32.17 L52.91 43.04 L54.96 '
    '29.34 L55.78 28.67 L57.06 27.63 L58.36 26.6 L59.69 25.57 L61.03 24.55 L62.4 23.53 L63.79 22.52 '
    'L65.2 21.51 L66.63 20.51 L68.09 19.52 L69.57 18.53 L71.07 17.55 L72.6 16.58 L74.16 15.61 L75.74 '
    '14.66 L77.35 13.72 L78.99 12.79 L80.66 11.88 L82.37 10.99 L84.13 10.13 L85.95 9.3 L87.85 8.54 '
    'L90 8 L90.04 10.57 L89.73 12.8 L89.31 14.91 L88.84 16.95 L88.32 18.93 L87.76 20.86 L87.17 22.75 '
    'L86.56 24.6 L85.93 26.41 L85.28 28.19 L84.61 29.94 L83.92 31.66 L83.22 33.34 L82.51 35 L81.79 '
    '36.63 L81.46 37.35 L66.4 40 L79.42 41.59 L78.77 42.88 L77.99 44.37 L77.19 45.85 L76.39 47.29 '
    'L75.58 48.71 L74.75 50.11 L73.92 51.48 L73.08 52.82 L72.48 53.75 L54.1 53.72 L69.86 57.58 L69.59 '
    '57.95 L68.7 59.16 L67.79 60.35 L66.87 61.52 L65.93 62.66 L64.99 63.77 L64.03 64.85 L63.05 65.91 '
    'L62.06 66.94 L61.06 67.94 L60.14 68.82 L41.53 67.15 L56.98 71.55 L56.88 71.64 L55.78 72.48 '
    'L54.66 73.29 L53.52 74.07 L52.35 74.8 L51.15 75.5 L49.92 76.15 L48.65 76.76 L47.33 77.31 L45.97 '
    '77.81 L44.56 78.25 L43.07 78.62 L41.5 78.91 L39.83 79.09 L38.01 79.13 L35.97 78.98 L33.53 78.48 '
    'Z M27.41 74.86 L29.14 72.94 L30.9 70.98 L32.7 68.99 L34.54 66.96 L36.42 64.89 L38.34 62.8 L40.29 '
    '60.66 L42.29 58.5 L44.32 56.29 L46.39 54.06 L48.51 51.79 L50.66 49.48 L52.85 47.14 L55.08 44.77 '
    'L57.35 42.36 L59.66 39.91 L62.01 37.44 L64.4 34.93 L66.83 32.38 L69.3 29.81 L71.82 27.2 L74.37 '
    '24.56 L76.98 21.89 L79.65 19.22 L79.65 19.22 L77.22 22.12 L74.8 24.95 L72.4 27.73 L70.04 30.48 '
    'L67.72 33.19 L65.43 35.86 L63.17 38.49 L60.96 41.08 L58.78 43.64 L56.63 46.16 L54.53 48.64 '
    'L52.46 51.08 L50.43 53.49 L48.44 55.86 L46.49 58.2 L44.57 60.5 L42.69 62.76 L40.85 64.98 L39.05 '
    '67.17 L37.29 69.33 L35.56 71.44 L33.88 73.52 L32.23 75.57 L30.62 77.57 Z';

/// The bare quill, with a round end.
const featherQuill =
    'M14.2 90.56 L15.52 88.92 L16.88 87.24 L18.28 85.53 L19.71 83.78 L21.18 82 L22.69 80.18 L24.24 '
    '78.33 L25.82 76.44 L27.44 74.52 L29.1 72.56 L32.61 75.54 L30.96 77.49 L29.34 79.4 L27.76 81.28 '
    'L26.23 83.12 L24.73 84.93 L23.26 86.7 L21.84 88.44 L20.45 90.14 L19.11 91.81 L17.8 93.44 L17.11 '
    '94.01 L16.25 94.29 L15.36 94.21 L14.56 93.8 L13.99 93.11 L13.71 92.25 L13.79 91.36 Z';

/// The square of the grid that the feather fills.
const featherBox = Rect.fromLTWH(7.9, 7.1, 88, 88);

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

final _vane = _outline(featherVane, evenOdd: true);
final _quill = _outline(featherQuill);

/// The part of the grid that has ink on it.
Rect get featherBounds => _vane.getBounds().expandToInclude(_quill.getBounds());

class _FeatherPainter extends CustomPainter {
  const _FeatherPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas.scale(size.width / featherBox.width, size.height / featherBox.height);
    canvas.translate(-featherBox.left, -featherBox.top);
    canvas.drawPath(_vane, paint);
    canvas.drawPath(_quill, paint);
  }

  @override
  bool shouldRepaint(_FeatherPainter old) => old.color != color;
}
