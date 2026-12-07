import 'package:flutter/widgets.dart';

/// The feather of the app's icon, drawn in one colour: beside the name at the
/// top of the library.
///
/// It is the same drawing as assets/icon/feather.svg (a test holds the two
/// together), on the 108 grid that the icon is drawn on. Its outline is made
/// once, when it is first needed; drawing it afterwards is two fills, and
/// the library's header does not move, so it is not drawn again as the covers
/// scroll.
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

/// The vane, with its shaft cut out of it, and the quill.
const featherVane =
    'M38.55 66.95 L36.09 62.94 L35.52 60.82 L35.28 59.03 L35.22 57.42 L35.28 55.93 L35.44 54.54 '
    'L35.67 53.22 L35.97 51.97 L36.33 50.78 L36.74 49.64 L37.2 48.55 L37.71 47.51 L38.26 46.51 L38.84 '
    '45.54 L39.47 44.62 L40.13 43.73 L40.83 42.88 L41.56 42.06 L42.32 41.27 L43.11 40.51 L43.94 39.79 '
    'L44.79 39.09 L45.67 38.42 L46.58 37.78 L47.52 37.17 L48.48 36.58 L49.47 36.02 L50.48 35.48 '
    'L51.51 34.96 L52.57 34.47 L53.66 34.01 L54.76 33.56 L55.89 33.14 L57.04 32.74 L58.21 32.36 '
    'L59.41 32.01 L60.62 31.67 L61.86 31.36 L63.13 31.08 L64.42 30.82 L65.73 30.58 L67.07 30.37 '
    'L68.45 30.2 L69.88 30.08 L71.35 30 L72.91 30.01 L74.61 30.16 L77 31 L77 31 L77.32 32.87 L77.08 '
    '34.18 L76.74 35.39 L76.33 36.53 L75.87 37.62 L75.39 38.69 L74.88 39.73 L74.35 40.75 L73.81 41.76 '
    'L73.25 42.75 L72.68 43.73 L72.09 44.69 L71.49 45.64 L70.88 46.58 L70.26 47.51 L69.63 48.43 '
    'L68.99 49.34 L68.34 50.24 L67.68 51.13 L66.9 52.15 L57.45 50.88 L65.75 53.6 L65.05 54.45 L64.34 '
    '55.29 L63.62 56.12 L62.88 56.93 L62.13 57.74 L61.37 58.53 L60.6 59.3 L59.11 60.72 L49.18 58.98 '
    'L57.72 61.94 L56.88 62.65 L56.01 63.33 L55.12 63.99 L54.21 64.63 L53.28 65.25 L52.32 65.84 '
    'L51.33 66.4 L50.3 66.92 L49.23 67.4 L48.12 67.84 L46.95 68.22 L45.7 68.52 L44.34 68.71 L42.82 '
    '68.74 L40.92 68.39 L38.55 66.95 Z M39.94 67.21 L41.8 64.91 L43.69 62.64 L45.61 60.41 L47.56 '
    '58.21 L49.56 56.06 L51.59 53.94 L53.67 51.87 L55.79 49.84 L57.95 47.85 L60.12 45.86 L62.22 43.77 '
    'L64.35 41.71 L66.53 39.68 L68.73 37.67 L68.35 37.17 L65.86 38.84 L63.4 40.54 L60.96 42.27 L58.54 '
    '44.04 L56.28 45.99 L54.08 48.01 L51.93 50.08 L49.81 52.18 L47.74 54.34 L45.72 56.53 L43.73 58.76 '
    'L41.78 61.03 L39.87 63.33 L37.99 65.65 Z';

const featherQuill =
    'M31.49 78.26 L40.78 66.16 A1.25 1.25 0 0 0 38.8 64.64 L29.51 76.74 A1.25 1.25 0 0 0 31.49 78.26 '
    'Z';

/// The part of the 108 grid the feather fills, a little over: a square from
/// its top left.
const featherBox = Rect.fromLTWH(29, 29.5, 49.5, 49.5);

Path _outline(String data, {bool evenOdd = false}) {
  final path = Path();
  if (evenOdd) path.fillType = PathFillType.evenOdd;
  final words = RegExp(r'[MLAZ]|-?\d*\.?\d+').allMatches(data).map((match) => match[0]!).toList();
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
      case 'A':
        final rx = number(), ry = number(), turn = number();
        final large = number() == 1, clockwise = number() == 1;
        final x = number(), y = number();
        path.arcToPoint(
          Offset(x, y),
          radius: Radius.elliptical(rx, ry),
          rotation: turn,
          largeArc: large,
          clockwise: clockwise,
        );
      case 'Z':
        path.close();
    }
  }
  return path;
}

final _vane = _outline(featherVane, evenOdd: true);
final _quill = _outline(featherQuill);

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
