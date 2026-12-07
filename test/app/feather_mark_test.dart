import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/app/feather_mark.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('the feather beside the name is the feather of the icon, on the desktop and on the phone', () {
    final desktop = File('assets/icon/feather.svg').readAsStringSync();
    expect([for (final match in RegExp(r' d="([^"]+)"').allMatches(desktop)) match[1]], [featherVane, featherQuill]);
    final phone = File('android/app/src/main/res/drawable/ic_launcher_foreground.xml').readAsStringSync();
    expect(
      [for (final match in RegExp(r'android:pathData="([^"]+)"').allMatches(phone)) match[1]],
      [featherVane, featherQuill],
    );
  });

  test('the feather fills the square it is drawn in, and keeps inside it', () {
    final ink = featherBounds;
    expect(featherBox.inflate(0.01).contains(ink.topLeft), isTrue);
    expect(featherBox.inflate(0.01).contains(ink.bottomRight), isTrue);
    expect(ink.height / featherBox.height, greaterThan(0.95));
    // Slimmer than it is tall: a feather, not a leaf.
    expect(ink.width, lessThan(ink.height));
  });

  test('on the phone the feather keeps to the part of the icon that no launcher cuts into', () {
    final phone = File('android/app/src/main/res/drawable/ic_launcher_foreground.xml').readAsStringSync();
    double of(String name) => double.parse(RegExp('android:$name="([-0-9.]+)"').firstMatch(phone)![1]!);
    final scale = of('scaleX');
    final shift = Offset(of('translateX'), of('translateY'));
    final ink = featherBounds;
    // A circle 66 across in the middle of the 108 grid is safe in every launcher.
    for (final corner in [ink.topLeft, ink.topRight, ink.bottomLeft, ink.bottomRight]) {
      expect((corner * scale + shift - const Offset(54, 54)).distance, lessThan(33));
    }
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
