// Says what the storage named in a connection file holds under a prefix, by
// folder, and deletes it if told to. For looking after the bucket, and for
// clearing away what a trial run put there. Says nothing about the key.
//
//   dart run tool/bucket.dart ~/.config/leaf/b2.json ""           everything
//   dart run tool/bucket.dart ~/.config/leaf/b2.json check delete
import 'dart:convert';
import 'dart:io';

import 'package:leaf/sync/remote.dart';
import 'package:leaf/sync/s3_remote.dart';

Future<void> main(List<String> arguments) async {
  if (arguments.length < 2) {
    stderr.writeln('usage: dart run tool/bucket.dart <connection file> <prefix> [delete]');
    exit(64);
  }
  final json = jsonDecode(File(arguments[0]).readAsStringSync()) as Map<String, dynamic>;
  // The whole bucket, whatever folder of it the connection is for.
  json.remove('folder');
  final remote = S3Remote(Connection.fromJson(json));
  final prefix = arguments[1];
  try {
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
    if (arguments.length > 2 && arguments[2] == 'delete') {
      for (final file in files) {
        await remote.delete(file.name);
      }
      stdout.writeln('deleted; left: ${(await remote.list(prefix)).length}');
    }
  } on RemoteFailure catch (failure) {
    stdout.writeln('FAILED: ${failure.message}');
    exit(1);
  }
  exit(0);
}
