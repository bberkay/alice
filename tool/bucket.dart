// Looks after the bucket named in a connection file: says what it holds
// under a prefix, folder by folder; deletes that; or carries one file there
// or back. For clearing away what a trial run put there, and for keeping
// things in the bucket that are not books, such as the copy of the key the
// phone's app is signed with. Says nothing about the bucket's own key.
//
//   dart run tool/bucket.dart ~/.config/alice/b2.json list ""
//   dart run tool/bucket.dart ~/.config/alice/b2.json delete check
//   dart run tool/bucket.dart ~/.config/alice/b2.json put alice.jks keys/alice.jks
//   dart run tool/bucket.dart ~/.config/alice/b2.json get keys/alice.jks alice.jks
import 'dart:convert';
import 'dart:io';

import 'package:alice/sync/remote.dart';
import 'package:alice/sync/s3_remote.dart';

Future<void> main(List<String> arguments) async {
  if (arguments.length < 3 || !const {'list', 'delete', 'put', 'get'}.contains(arguments[1])) {
    stderr.writeln('usage: dart run tool/bucket.dart <connection file> list|delete <prefix>');
    stderr.writeln('       dart run tool/bucket.dart <connection file> put <file> <name> | get <name> <file>');
    exit(64);
  }
  final json = jsonDecode(File(arguments[0]).readAsStringSync()) as Map<String, dynamic>;
  // The whole bucket, whatever folder of it the connection is for.
  json.remove('folder');
  final remote = S3Remote(Connection.fromJson(json));
  try {
    switch (arguments[1]) {
      case 'put':
        final file = File(arguments[2]);
        await remote.send(file, arguments[3]);
        stdout.writeln('sent ${file.lengthSync()} bytes as "${arguments[3]}"');
      case 'get':
        final file = File(arguments[3]);
        await remote.fetch(arguments[2], file);
        stdout.writeln('fetched "${arguments[2]}": ${file.lengthSync()} bytes');
      default:
        final prefix = arguments[2];
        final files = await remote.list(prefix);
        final folders = <String, ({int files, int bytes})>{};
        for (final file in files) {
          final folder = file.name.contains('/') ? file.name.substring(0, file.name.lastIndexOf('/')) : '.';
          final so = folders[folder] ?? (files: 0, bytes: 0);
          folders[folder] = (files: so.files + 1, bytes: so.bytes + file.size);
        }
        stdout.writeln('${files.length} files under "$prefix"');
        for (final entry in folders.entries) {
          stdout.writeln('  ${entry.key}: ${entry.value.files} files, ${entry.value.bytes} bytes');
        }
        if (arguments[1] == 'delete') {
          for (final file in files) {
            await remote.delete(file.name);
          }
          stdout.writeln('deleted; left: ${(await remote.list(prefix)).length}');
        }
    }
  } on RemoteFailure catch (failure) {
    stdout.writeln('FAILED: ${failure.message}');
    exit(1);
  }
  exit(0);
}
