import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:alice/app/paths.dart';

void main() {
  FileSystemException refused(int code) => FileSystemException('refused', 'a file', OSError('', code));

  test('on Windows a file that is in use for a moment is tried again', () {
    var tries = 0;
    final result = insist(() => ++tries < 4 ? throw refused(32) : 'done', onWindows: true);
    expect((result, tries), ('done', 4));
  });

  test('a file that stays in use is given up on', () {
    var tries = 0;
    void fail() {
      tries++;
      throw refused(5);
    }

    expect(() => insist(fail, onWindows: true), throwsA(isA<FileSystemException>()));
    expect(tries, 20);
  });

  test('any other failure, and any failure elsewhere than on Windows, is told at once', () {
    var tries = 0;
    void fail(int code) {
      tries++;
      throw refused(code);
    }

    expect(() => insist(() => fail(2), onWindows: true), throwsA(isA<FileSystemException>()));
    expect(() => insist(() => fail(32), onWindows: false), throwsA(isA<FileSystemException>()));
    expect(tries, 2);
  });

  test('a file is replaced whole', () {
    final folder = Directory.systemTemp.createTempSync('alice-paths-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/a.json');
    writeWhole(file, 'one');
    writeWhole(file, 'two');
    expect(file.readAsStringSync(), 'two');
    expect(folder.listSync(), hasLength(1));
  });
}
