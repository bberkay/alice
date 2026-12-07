import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/version.dart';

void main() {
  test('the version the settings page shows is the one the app is built as', () {
    final built = RegExp(r'^version: ([0-9.]+)\+', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync());
    expect(built?.group(1), appVersion);
  });
}
