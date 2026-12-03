import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

import 'remote.dart';

/// What is needed to reach a bucket: where it is, what it is called, and the
/// key that opens it.
class Connection {
  const Connection({
    required this.endpoint,
    required this.bucket,
    required this.keyId,
    required this.key,
    this.folder = '',
    this.secure = true,
  });

  factory Connection.fromJson(Map<String, dynamic> json) {
    final address = (json['endpoint'] as String).trim();
    final folder = ((json['folder'] as String?) ?? '').trim().replaceAll(RegExp(r'^/+|/+$'), '');
    return Connection(
      endpoint: address.replaceFirst(RegExp(r'^https?://'), '').replaceAll('/', ''),
      bucket: (json['bucket'] as String).trim(),
      keyId: (json['keyId'] as String).trim(),
      key: ((json['applicationKey'] ?? json['key']) as String).trim(),
      folder: folder.isEmpty ? '' : '$folder/',
      secure: !address.startsWith('http://'),
    );
  }

  /// Such as "s3.eu-central-003.backblazeb2.com".
  final String endpoint;
  final String bucket;
  final String keyId;
  final String key;

  /// A folder of the bucket to keep everything in, ending in a slash, or
  /// nothing for the bucket itself. For trying things out beside the real
  /// library.
  final String folder;

  /// Whether the storage is spoken to over an encrypted connection. Only a
  /// test's own stand-in on this machine is not.
  final bool secure;

  /// The part of the endpoint that names the data centre, which every
  /// request has to be signed for.
  String get region {
    final parts = endpoint.split('.');
    return parts.length > 2 && parts.first == 's3' ? parts[1] : 'us-east-1';
  }

  bool get isComplete => endpoint.isNotEmpty && bucket.isNotEmpty && keyId.isNotEmpty && key.isNotEmpty;

  Map<String, Object?> toJson() => {
    'endpoint': secure ? endpoint : 'http://$endpoint',
    'bucket': bucket,
    'keyId': keyId,
    'applicationKey': key,
    if (folder.isNotEmpty) 'folder': folder,
  };
}

/// A bucket reached the way Amazon's S3 is, which Backblaze B2 and many
/// other stores understand.
class S3Remote implements Remote {
  S3Remote(this.connection, {HttpClient? client, DateTime Function()? now})
    : _client = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 8)),
      _now = now ?? DateTime.now;

  static const _empty = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

  /// How long a small request may take, and how long a large one may stand
  /// still, before the connection counts as lost.
  static const _patience = Duration(seconds: 20);

  final Connection connection;
  final HttpClient _client;
  final DateTime Function() _now;

  @override
  Future<List<RemoteFile>> list(String folder) async {
    final files = <RemoteFile>[];
    final inside = connection.folder;
    String? next;
    do {
      final answer = await _ask(
        'GET',
        null,
        query: {'list-type': '2', 'prefix': '$inside$folder', 'max-keys': '1000', 'continuation-token': ?next},
      );
      final text = await _text(answer);
      if (answer.statusCode != 200) throw _refused(answer.statusCode, text);
      try {
        final listing = XmlDocument.parse(text).rootElement;
        for (final entry in listing.findElements('Contents')) {
          files.add((
            name: entry.getElement('Key')!.innerText.substring(inside.length),
            size: int.parse(entry.getElement('Size')!.innerText),
            mark: entry.getElement('ETag')?.innerText.replaceAll('"', '') ?? '',
          ));
        }
        next = listing.getElement('IsTruncated')?.innerText == 'true'
            ? listing.getElement('NextContinuationToken')?.innerText
            : null;
      } on FormatException {
        throw const RemoteFailure('The storage answered with something that cannot be read');
      }
    } while (next != null);
    return files;
  }

  @override
  Future<Uint8List?> read(String name) async {
    final answer = await _ask('GET', name);
    if (answer.statusCode == 404) {
      await _text(answer);
      return null;
    }
    if (answer.statusCode != 200) throw _refused(answer.statusCode, await _text(answer));
    final bytes = BytesBuilder(copy: false);
    await _guard(() => answer.timeout(_patience).forEach(bytes.add));
    return bytes.takeBytes();
  }

  @override
  Future<String> write(String name, List<int> bytes) async {
    final answer = await _ask('PUT', name, payload: sha256.convert(bytes).toString(), bytes: bytes);
    return _written(answer);
  }

  @override
  Future<void> fetch(String name, File into) async {
    final answer = await _ask('GET', name);
    if (answer.statusCode != 200) throw _refused(answer.statusCode, await _text(answer));
    await _guard(() => answer.timeout(_patience).pipe(into.openWrite()));
  }

  @override
  Future<String> send(File from, String name, {String? sha256}) async {
    final fingerprint = sha256 ?? (await _sha256.bind(from.openRead()).first).toString();
    final answer = await _ask('PUT', name, payload: fingerprint, file: from);
    return _written(answer);
  }

  @override
  Future<void> delete(String name) async {
    final answer = await _ask('DELETE', name);
    final text = await _text(answer);
    if (answer.statusCode != 204 && answer.statusCode != 200 && answer.statusCode != 404) {
      throw _refused(answer.statusCode, text);
    }
  }

  @override
  void close() => _client.close(force: true);

  Future<String> _written(HttpClientResponse answer) async {
    final text = await _text(answer);
    if (answer.statusCode != 200) throw _refused(answer.statusCode, text);
    return answer.headers.value('etag')?.replaceAll('"', '') ?? '';
  }

  /// Sends one signed request and returns the answer, its body not yet read.
  /// [name] is null for a request about the bucket itself. The request
  /// carries [bytes], or what is in [file], or nothing.
  Future<HttpClientResponse> _ask(
    String method,
    String? name, {
    Map<String, String> query = const {},
    String payload = _empty,
    List<int>? bytes,
    File? file,
  }) {
    return _guard(() async {
      final path = name == null
          ? '/${encodePart(connection.bucket)}'
          : '/${encodePath('${connection.bucket}/${connection.folder}$name')}';
      final sorted = query.keys.toList()..sort();
      final asked = [for (final key in sorted) '${encodePart(key)}=${encodePart(query[key]!)}'].join('&');
      final time = _now().toUtc();
      final stamp = amzTime(time);
      final headers = {'host': connection.endpoint, 'x-amz-content-sha256': payload, 'x-amz-date': stamp};
      final authorization = authorize(
        method: method,
        path: path,
        query: asked,
        headers: headers,
        payload: payload,
        time: time,
        region: connection.region,
        keyId: connection.keyId,
        key: connection.key,
      );
      final scheme = connection.secure ? 'https' : 'http';
      final address = Uri.parse('$scheme://${connection.endpoint}$path${asked.isEmpty ? '' : '?$asked'}');
      final request = await _client.openUrl(method, address);
      request.headers
        ..set('x-amz-content-sha256', payload)
        ..set('x-amz-date', stamp)
        ..set('authorization', authorization);
      try {
        if (bytes != null) {
          request.contentLength = bytes.length;
          request.add(bytes);
        } else if (file != null) {
          request.contentLength = file.lengthSync();
          // A piece at a time, so that a connection that has stopped taking
          // them is noticed.
          await for (final piece in file.openRead()) {
            request.add(piece);
            await request.flush().timeout(_patience);
          }
        }
        return await request.close().timeout(file == null ? _patience : const Duration(seconds: 60));
      } on Object {
        request.abort();
        rethrow;
      }
    });
  }

  Future<String> _text(HttpClientResponse answer) {
    return _guard(() => answer.timeout(_patience).transform(utf8.decoder).join());
  }

  /// Turns the many ways a connection can fail into the one this app knows.
  Future<T> _guard<T>(Future<T> Function() work) async {
    try {
      return await work();
    } on SocketException {
      throw const RemoteFailure('No connection', offline: true);
    } on TlsException {
      throw const RemoteFailure('No connection', offline: true);
    } on HttpException {
      throw const RemoteFailure('The connection broke off', offline: true);
    } on TimeoutException {
      throw const RemoteFailure('The connection broke off', offline: true);
    }
  }

  static RemoteFailure _refused(int status, String text) {
    final code = RegExp(r'<Code>([^<]+)</Code>').firstMatch(text)?.group(1);
    if (code == 'RequestTimeTooSkewed') return const RemoteFailure("This device's clock is wrong");
    return switch (status) {
      401 || 403 => RemoteFailure('The storage does not accept this key (${code ?? status})'),
      404 when code == 'NoSuchKey' => const RemoteFailure('The storage has no such file', missing: true),
      404 => RemoteFailure('The storage has no such bucket (${code ?? status})'),
      _ => RemoteFailure('The storage answered with an error (${code ?? status})'),
    };
  }
}

/// The fingerprint function, under a name that a parameter cannot hide.
const _sha256 = sha256;

/// The time the way signed requests carry it: 20261203T101500Z.
String amzTime(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  final utc = time.toUtc();
  return '${utc.year}${two(utc.month)}${two(utc.day)}T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
}

/// Makes a piece of an address safe to send: everything but letters, digits
/// and "-_.~" is written as its bytes.
String encodePart(String text) {
  final out = StringBuffer();
  for (final byte in utf8.encode(text)) {
    final plain =
        (byte >= 0x41 && byte <= 0x5A) ||
        (byte >= 0x61 && byte <= 0x7A) ||
        (byte >= 0x30 && byte <= 0x39) ||
        byte == 0x2D ||
        byte == 0x5F ||
        byte == 0x2E ||
        byte == 0x7E;
    out.write(plain ? String.fromCharCode(byte) : '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
  }
  return out.toString();
}

/// The same for a path, whose slashes stay.
String encodePath(String path) => path.split('/').map(encodePart).join('/');

/// The "Authorization" header of a request, signed the way S3 wants it
/// (AWS Signature Version 4). [headers] are the headers that are signed,
/// their names in lower case; [query] is already encoded and sorted.
String authorize({
  required String method,
  required String path,
  required String query,
  required Map<String, String> headers,
  required String payload,
  required DateTime time,
  required String region,
  required String keyId,
  required String key,
}) {
  final stamp = amzTime(time);
  final day = stamp.substring(0, 8);
  final names = headers.keys.toList()..sort();
  final request = [
    method,
    path.isEmpty ? '/' : path,
    query,
    for (final name in names) '$name:${headers[name]!.trim()}',
    '',
    names.join(';'),
    payload,
  ].join('\n');
  final scope = '$day/$region/s3/aws4_request';
  final toSign = ['AWS4-HMAC-SHA256', stamp, scope, sha256.convert(utf8.encode(request)).toString()].join('\n');
  List<int> seal(List<int> with_, String text) => Hmac(sha256, with_).convert(utf8.encode(text)).bytes;
  final signingKey = seal(seal(seal(seal(utf8.encode('AWS4$key'), day), region), 's3'), 'aws4_request');
  final signature = Hmac(sha256, signingKey).convert(utf8.encode(toSign)).toString();
  return 'AWS4-HMAC-SHA256 Credential=$keyId/$scope, SignedHeaders=${names.join(';')}, Signature=$signature';
}
