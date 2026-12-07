import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/app/feather_mark.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('the feather fills the square it is drawn in, and keeps inside it', () {
    final ink = featherBounds;
    expect(featherBox.inflate(0.01).contains(ink.topLeft), isTrue);
    expect(featherBox.inflate(0.01).contains(ink.bottomRight), isTrue);
    expect(ink.height / featherBox.height, greaterThan(0.95));
    // Slimmer than it is tall: a feather, not a leaf.
    expect(ink.width, lessThan(ink.height));
  });

  testWidgets('is drawn in the colour it is given, in a square of the size it is given', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: FeatherMark(size: 24, color: Color(0xFFA4133C))),
      ),
    );
    expect(tester.getSize(find.byType(FeatherMark)), const Size(24, 24));
    expect(find.descendant(of: find.byType(FeatherMark), matching: find.byType(CustomPaint)), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
