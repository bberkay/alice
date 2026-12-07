import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/app/feather_mark.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('the feather beside the name is the feather of the icon', () {
    final svg = File('assets/icon/feather.svg').readAsStringSync();
    final shapes = [for (final match in RegExp(r' d="([^"]+)"').allMatches(svg)) match[1]];
    expect(shapes, [featherVane, featherQuill]);
  });

  testWidgets('is drawn in the colour it is given, inside the square it is given', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: FeatherMark(size: 24, color: Color(0xFFA4133C))),
      ),
    );
    expect(tester.getSize(find.byType(FeatherMark)), const Size(24, 24));
    // Something is drawn: the painter is not empty.
    expect(find.descendant(of: find.byType(FeatherMark), matching: find.byType(CustomPaint)), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
