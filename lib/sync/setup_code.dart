import 'dart:convert';

import 's3_remote.dart';

/// A setup code is a connection written as one line, for carrying it from the
/// device that is set up to the one that is not: shown as a picture to point
/// a camera at, or copied and pasted. It looks like a link, so that a camera
/// app offers to open it in Feather; what it carries comes after the "#", which
/// the phone's own records of opened links leave out.
const _start = 'leaf://setup#';

String writeSetupCode(Connection connection) {
  final json = jsonEncode({
    'e': connection.secure ? connection.endpoint : 'http://${connection.endpoint}',
    'b': connection.bucket,
    'i': connection.keyId,
    'k': connection.key,
    if (connection.folder.isNotEmpty) 'f': connection.folder,
  });
  return _start + base64Url.encode(utf8.encode(json)).replaceAll('=', '');
}

/// The connection in [text], which may have other things around the code, or
/// null if there is no whole code in it.
Connection? readSetupCode(String text) {
  final at = text.indexOf(_start);
  if (at < 0) return null;
  final code = RegExp(r'^[A-Za-z0-9_-]+').stringMatch(text.substring(at + _start.length));
  if (code == null) return null;
  try {
    final json = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(code)))) as Map<String, dynamic>;
    final connection = Connection.fromJson({
      'endpoint': json['e'],
      'bucket': json['b'],
      'keyId': json['i'],
      'applicationKey': json['k'],
      'folder': json['f'],
    });
    return connection.isComplete ? connection : null;
  } on Object {
    return null;
  }
}
