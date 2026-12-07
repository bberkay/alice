import 'package:flutter/widgets.dart';

/// The feather of the app's icon, drawn in one colour: beside the name at the
/// top of the library.
///
/// It is a quill feather: a vane on a curved shaft, with two splits between
/// its barbs on each side, and the bare quill below. The owner chose it from
/// three that were drawn (2026-12-07), after finding that the first feather,
/// small and in one colour, looked like a leaf. The icon has the same shapes
/// (assets/icon/feather.svg and the phone's ic_launcher_foreground.xml; a
/// test holds the three together).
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
    'M33.51 76.32 L31.1 72.54 L30.61 70.54 L30.45 68.83 L30.47 67.27 L30.6 65.82 L30.83 64.44 L31.13 '
    '63.12 L31.49 61.83 L31.89 60.58 L32.35 59.36 L32.84 58.16 L33.36 56.99 L33.93 55.83 L34.52 54.68 '
    'L35.14 53.55 L35.79 52.42 L36.46 51.31 L37.17 50.21 L37.89 49.11 L38.15 48.73 L42.58 60.89 '
    'L40.73 45.16 L41.02 44.78 L41.86 43.71 L42.71 42.64 L43.59 41.58 L44.49 40.52 L45.41 39.46 '
    'L46.35 38.4 L47.3 37.34 L48.28 36.29 L49.28 35.23 L50.3 34.18 L51.33 33.13 L51.86 32.6 L55.61 '
    '43.96 L55.12 29.46 L55.68 28.94 L56.81 27.89 L57.97 26.85 L59.14 25.8 L60.34 24.76 L61.56 23.72 '
    'L62.81 22.69 L64.07 21.65 L65.36 20.62 L66.67 19.6 L68.01 18.57 L69.38 17.56 L70.78 16.55 L72.2 '
    '15.54 L73.66 14.55 L75.16 13.57 L76.7 12.61 L78.28 11.66 L79.92 10.74 L81.63 9.86 L83.45 9.03 '
    'L85.42 8.3 L88 8 L88.72 10.7 L88.76 12.9 L88.62 14.96 L88.39 16.94 L88.08 18.85 L87.71 20.72 '
    'L87.31 22.54 L86.86 24.33 L86.38 26.08 L85.87 27.8 L85.34 29.49 L84.78 31.15 L84.21 32.78 L83.61 '
    '34.39 L82.99 35.97 L82.35 37.53 L81.7 39.06 L81.03 40.57 L80.93 40.8 L64.93 44.58 L78.61 45.61 '
    'L78.21 46.39 L77.47 47.79 L76.71 49.17 L75.95 50.52 L75.16 51.85 L74.37 53.17 L73.56 54.45 '
    'L72.74 55.72 L71.91 56.96 L71.06 58.19 L70.2 59.38 L69.32 60.56 L50.76 61.61 L66.06 64.6 L65.69 '
    '65.02 L64.74 66.08 L63.78 67.11 L62.81 68.11 L61.81 69.09 L60.8 70.03 L59.77 70.95 L58.72 71.84 '
    'L57.65 72.7 L56.56 73.52 L55.44 74.31 L54.3 75.06 L53.13 75.77 L51.93 76.43 L50.69 77.05 L49.41 '
    '77.62 L48.08 78.13 L46.69 78.57 L45.23 78.92 L43.68 79.18 L42.01 79.3 L40.14 79.22 L37.9 78.78 Z '
    'M31.82 74.76 L33.55 72.98 L35.31 71.15 L37.08 69.28 L38.88 67.36 L40.7 65.4 L42.54 63.4 L44.4 '
    '61.34 L46.29 59.24 L48.19 57.1 L50.12 54.91 L52.07 52.68 L54.03 50.4 L56.02 48.08 L58.03 45.71 '
    'L60.07 43.3 L62.12 40.85 L64.2 38.35 L66.3 35.8 L68.42 33.21 L70.57 30.58 L72.74 27.91 L74.93 '
    '25.2 L77.16 22.44 L79.45 19.67 L79.45 19.67 L77.45 22.66 L75.44 25.57 L73.43 28.43 L71.44 31.25 '
    'L69.46 34.01 L67.5 36.73 L65.55 39.4 L63.63 42.02 L61.71 44.6 L59.82 47.14 L57.94 49.63 L56.09 '
    '52.07 L54.25 54.47 L52.42 56.82 L50.62 59.12 L48.83 61.39 L47.06 63.6 L45.31 65.78 L43.58 67.9 '
    'L41.87 69.99 L40.17 72.03 L38.5 74.02 L36.84 75.97 L35.2 77.88 Z';

/// The bare quill, with a round end.
const featherQuill =
    'M16.3 90.17 L17.92 88.65 L19.56 87.08 L21.22 85.45 L22.91 83.77 L24.63 82.04 L26.37 80.25 L28.13 '
    '78.4 L29.92 76.51 L31.73 74.55 L33.57 72.55 L37.27 75.91 L35.41 77.94 L33.57 79.92 L31.76 81.85 '
    'L29.97 83.72 L28.2 85.54 L26.45 87.3 L24.73 89.01 L23.03 90.67 L21.36 92.28 L19.7 93.83 L18.87 '
    '94.34 L17.91 94.5 L16.96 94.27 L16.17 93.7 L15.66 92.87 L15.5 91.91 L15.73 90.96 Z';

/// The square of the grid that the feather fills.
const featherBox = Rect.fromLTWH(8.1, 7.2, 88, 88);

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
