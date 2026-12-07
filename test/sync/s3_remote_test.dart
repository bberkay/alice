import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:alice/sync/remote.dart';
import 'package:alice/sync/s3_remote.dart';
import 'package:alice/sync/setup_code.dart';

import '../support/fake_s3.dart';

void main() {
  group('signing', () {
    // The worked examples of Amazon's own description of the scheme.
    const key = 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY';
    const empty = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
    final time = DateTime.utc(2013, 5, 24);

    test('a request for a file is signed as Amazon signs it', () {
      final header = authorize(
        method: 'GET',
        path: '/test.txt',
        query: '',
        headers: {
          'host': 'examplebucket.s3.amazonaws.com',
          'range': 'bytes=0-9',
          'x-amz-content-sha256': empty,
          'x-amz-date': '20130524T000000Z',
        },
        payload: empty,
        time: time,
        region: 'us-east-1',
        keyId: 'AKIAIOSFODNN7EXAMPLE',
        key: key,
      );
      expect(
        header,
        'AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, '
        'SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, '
        'Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41',
      );
    });

    test('and so is a request for a listing', () {
      final header = authorize(
        method: 'GET',
        path: '/',
        query: 'max-keys=2&prefix=J',
        headers: {
          'host': 'examplebucket.s3.amazonaws.com',
          'x-amz-content-sha256': empty,
          'x-amz-date': '20130524T000000Z',
        },
        payload: empty,
        time: time,
        region: 'us-east-1',
        keyId: 'AKIAIOSFODNN7EXAMPLE',
        key: key,
      );
      expect(header, endsWith('Signature=34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7'));
    });

    test('what is not plain in an address is written as its bytes', () {
      expect(encodePart('a b/ç~_-.'), 'a%20b%2F%C3%A7~_-.');
      expect(encodePath('try out/meta/x.json'), 'try%20out/meta/x.json');
      expect(amzTime(DateTime.utc(2026, 12, 3, 9, 5, 7)), '20261203T090507Z');
    });

    test('the data centre is read from the address', () {
      Connection at(String endpoint) =>
          Connection.fromJson({'endpoint': endpoint, 'bucket': 'b', 'keyId': 'i', 'applicationKey': 'k'});
      expect(at('s3.eu-central-003.backblazeb2.com').region, 'eu-central-003');
      expect(at(' https://s3.eu-central-003.backblazeb2.com/ ').endpoint, 's3.eu-central-003.backblazeb2.com');
      expect(at('https://s3.eu-central-003.backblazeb2.com').secure, isTrue);
    });
  });

  group('a setup code', () {
    const connection = Connection(
      endpoint: 's3.eu-central-003.backblazeb2.com',
      bucket: 'alice-abcdefghij',
      keyId: '0031234567890ab0000000001',
      key: 'K003abcdefghijklmnopqrstuvwxy/+',
    );

    test('carries a connection from one device to the other', () {
      final code = writeSetupCode(connection);
      expect(code, startsWith('alice://setup#'));
      expect(code, isNot(contains(connection.key)));
      final read = readSetupCode(code)!;
      expect(read.toJson(), connection.toJson());
      expect(read.secure, isTrue);
    });

    test('is found among whatever was copied with it', () {
      final code = writeSetupCode(connection);
      expect(readSetupCode('Here it is:\n  $code \nBye')!.bucket, 'alice-abcdefghij');
    });

    test('keeps the folder it is for', () {
      const trial = Connection(endpoint: 'e.example', bucket: 'b', keyId: 'i', key: 'k', folder: 'check/');
      expect(readSetupCode(writeSetupCode(trial))!.folder, 'check/');
    });

    test('that is cut short, or is something else, is no code', () {
      final code = writeSetupCode(connection);
      expect(readSetupCode(code.substring(0, code.length - 20)), isNull);
      expect(readSetupCode('alice://setup#'), isNull);
      expect(readSetupCode('https://example.com/#abc'), isNull);
      expect(readSetupCode(''), isNull);
      final hollow = base64Url.encode(utf8.encode('{"e":"x","b":"","i":"i","k":"k"}'));
      expect(readSetupCode('alice://setup#$hollow'), isNull);
    });
  });

  group('the storage', () {
    late FakeS3 s3;
    late S3Remote remote;
    late Directory folder;

    setUp(() async {
      s3 = await FakeS3.start();
      remote = S3Remote(s3.connection());
      folder = Directory.systemTemp.createTempSync('alice-s3-');
    });

    tearDown(() async {
      remote.close();
      await s3.stop();
      folder.deleteSync(recursive: true);
    });

    test('keeps small files, lists them with their marks, and gives them back', () async {
      final words = utf8.encode('Çok güzel.');
      final mark = await remote.write('meta/a.json', words);
      await remote.write('state/a.json', utf8.encode('{}'));

      expect(await remote.read('meta/a.json'), words);
      expect(await remote.read('meta/none.json'), isNull);
      expect(await remote.list('meta/'), [(name: 'meta/a.json', size: words.length, mark: mark)]);
      expect((await remote.list('')).map((file) => file.name), ['meta/a.json', 'state/a.json']);

      await remote.delete('meta/a.json');
      await remote.delete('meta/a.json');
      expect(await remote.list('meta/'), isEmpty);
    });

    test('lists more files than come in one answer', () async {
      s3.page = 2;
      for (var i = 0; i < 5; i++) {
        await remote.write('meta/$i.json', [i]);
      }
      s3.requests.clear();
      expect((await remote.list('meta/')).map((file) => file.name), [for (var i = 0; i < 5; i++) 'meta/$i.json']);
      expect(s3.requests, hasLength(3));
    });

    test('sends a book from its file and fetches it into one', () async {
      final book = File('${folder.path}/book.pdf')..writeAsBytesSync(List.generate(700000, (i) => (i * 7) & 0xFF));
      await remote.send(book, 'books/abc.pdf');
      expect(s3.files['books/abc.pdf'], book.readAsBytesSync());

      final copy = File('${folder.path}/copy.pdf');
      await remote.fetch('books/abc.pdf', copy);
      expect(copy.readAsBytesSync(), book.readAsBytesSync());

      await expectLater(
        remote.fetch('books/none.pdf', File('${folder.path}/none.pdf')),
        throwsA(isA<RemoteFailure>().having((failure) => failure.missing, 'missing', isTrue)),
      );
    });

    test('keeps to its folder of the bucket, whatever the folder is called', () async {
      s3.files['meta/elsewhere.json'] = Uint8List(1);
      final inside = S3Remote(s3.connection(folder: 'try out/'));
      addTearDown(inside.close);
      await inside.write('meta/a.json', [1]);
      expect(s3.files.keys, containsAll(['try out/meta/a.json', 'meta/elsewhere.json']));
      expect((await inside.list('')).map((file) => file.name), ['meta/a.json']);
      expect(await inside.read('meta/a.json'), [1]);
      await inside.delete('meta/a.json');
      expect(s3.files.keys, ['meta/elsewhere.json']);
    });

    test('says so when the key is not the right one', () async {
      final wrong = S3Remote(s3.connection(key: 'another'));
      addTearDown(wrong.close);
      await expectLater(
        wrong.list(''),
        throwsA(
          isA<RemoteFailure>()
              .having((failure) => failure.message, 'message', contains('does not accept this key'))
              .having((failure) => failure.offline, 'offline', isFalse),
        ),
      );
    });

    test('says so when it cannot be reached', () async {
      await s3.stop();
      await expectLater(
        remote.list(''),
        throwsA(isA<RemoteFailure>().having((failure) => failure.offline, 'offline', isTrue)),
      );
      await expectLater(remote.write('meta/a.json', [1]), throwsA(isA<RemoteFailure>()));
    });
  });
}
