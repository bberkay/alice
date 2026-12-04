import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:leaf/sync/s3_remote.dart';

/// A stand-in for the storage that listens on this machine and speaks the
/// little of S3 that Feather uses. It checks every request's signature against
/// what was really sent, so a request that is signed for one thing and asks
/// another is refused, as the real storage would.
class FakeS3 {
  FakeS3._(this._server);

  static Future<FakeS3> start() async {
    final s3 = FakeS3._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    s3._server.listen(s3._answer);
    return s3;
  }

  final HttpServer _server;
  final files = <String, Uint8List>{};

  /// Every request that came, as "GET /bucket/name".
  final requests = <String>[];

  /// How many files a listing gives at a time.
  var page = 1000;

  static const bucket = 'bucket';
  static const keyId = 'key-id';
  static const key = 'key/with+signs';

  Connection connection({String key = FakeS3.key, String folder = ''}) => Connection(
    endpoint: '127.0.0.1:${_server.port}',
    bucket: bucket,
    keyId: keyId,
    key: key,
    folder: folder,
    secure: false,
  );

  Future<void> stop() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final body = (await request.fold(BytesBuilder(), (all, piece) => all..add(piece))).takeBytes();
    requests.add('${request.method} ${request.uri.path}');
    final response = request.response;
    void refuse(int status, String code) {
      response.statusCode = status;
      response.write('<?xml version="1.0"?><Error><Code>$code</Code></Error>');
    }

    final payload = request.headers.value('x-amz-content-sha256') ?? '';
    final stamp = request.headers.value('x-amz-date') ?? '';
    final expected = authorize(
      method: request.method,
      path: request.uri.path,
      query: request.uri.query,
      headers: {'host': request.headers.value('host')!, 'x-amz-content-sha256': payload, 'x-amz-date': stamp},
      payload: payload,
      time: DateTime.parse('${stamp.substring(0, 8)}T${stamp.substring(9, 15)}Z'),
      region: 'us-east-1',
      keyId: keyId,
      key: key,
    );
    final name = Uri.decodeComponent(request.uri.path).replaceFirst(RegExp('^/$bucket/?'), '');
    if (request.headers.value('authorization') != expected) {
      refuse(403, 'SignatureDoesNotMatch');
    } else if (payload != sha256.convert(body).toString()) {
      refuse(400, 'XAmzContentSHA256Mismatch');
    } else if (!request.uri.path.startsWith('/$bucket')) {
      refuse(404, 'NoSuchBucket');
    } else if (name.isEmpty) {
      _list(request);
    } else if (request.method == 'PUT') {
      files[name] = body;
      response.headers.set('etag', '"${md5.convert(body)}"');
    } else if (request.method == 'DELETE') {
      files.remove(name);
      response.statusCode = 204;
    } else if (files.containsKey(name)) {
      response.add(files[name]!);
    } else {
      refuse(404, 'NoSuchKey');
    }
    await response.close();
  }

  void _list(HttpRequest request) {
    final asked = request.uri.queryParameters;
    final names = files.keys.where((name) => name.startsWith(asked['prefix'] ?? '')).toList()..sort();
    final from = int.parse(asked['continuation-token'] ?? '0');
    final more = from + page < names.length;
    const escape = HtmlEscape(HtmlEscapeMode.element);
    request.response.write(
      [
        '<?xml version="1.0" encoding="UTF-8"?><ListBucketResult>',
        '<IsTruncated>$more</IsTruncated>',
        if (more) '<NextContinuationToken>${from + page}</NextContinuationToken>',
        for (final name in names.skip(from).take(page))
          '<Contents><Key>${escape.convert(name)}</Key><Size>${files[name]!.length}</Size>'
              '<ETag>&quot;${md5.convert(files[name]!)}&quot;</ETag></Contents>',
        '</ListBucketResult>',
      ].join(),
    );
  }
}
