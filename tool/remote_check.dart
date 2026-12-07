// Tries the storage named in a connection file: writes a small file, lists
// it, reads it back, sends a larger one from disk, and removes both. Says what
// worked and nothing about the key.
//
//   dart run tool/remote_check.dart ~/.config/alice/b2.json
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:alice/sync/remote.dart';
import 'package:alice/sync/s3_remote.dart';

Future<void> main(List<String> arguments) async {
  if (arguments.isEmpty) {
    stderr.writeln('usage: dart run tool/remote_check.dart <connection file>');
    exit(64);
  }
  final connection = Connection.fromJson(jsonDecode(File(arguments.first).readAsStringSync()) as Map<String, dynamic>);
  if (!connection.isComplete) {
    stderr.writeln('The connection file is not filled in.');
    exit(65);
  }
  final remote = S3Remote(connection);
  final tag = Random().nextInt(1 << 30).toRadixString(36);
  final small = 'check/$tag.txt';
  final large = 'check/$tag.bin';
  final words = utf8.encode('Alice was here at ${DateTime.now().toUtc().toIso8601String()}. Çok güzel.');
  final watch = Stopwatch()..start();
  String took() {
    final time = watch.elapsedMilliseconds;
    watch.reset();
    return '$time ms';
  }

  try {
    stdout.writeln('endpoint ${connection.endpoint}, region ${connection.region}');
    final before = await remote.list('');
    stdout.writeln('list: ${before.length} files in the bucket (${took()})');
    final mark = await remote.write(small, words);
    stdout.writeln('write: ok, mark ${mark.length} characters (${took()})');
    final listed = await remote.list('check/');
    stdout.writeln(
      'list check/: ${listed.map((f) => '${f.name.split('/').last == '$tag.txt' ? 'ours' : 'other'} ${f.size} bytes').join(', ')} (${took()})',
    );
    final same = listed.any((file) => file.name == small && file.mark == mark && file.size == words.length);
    stdout.writeln('listed with the same mark and size: $same');
    final back = await remote.read(small);
    stdout.writeln(
      'read: ${back != null && utf8.decode(back) == utf8.decode(words) ? 'the same words' : 'DIFFERENT'} (${took()})',
    );
    stdout.writeln(
      'read a file that is not there: ${await remote.read('check/none-$tag') == null ? 'null, as it should be' : 'SOMETHING'} (${took()})',
    );

    final folder = Directory.systemTemp.createTempSync('alice-check-');
    final file = File('${folder.path}/large.bin')..writeAsBytesSync(List.generate(3 << 20, (i) => (i * 31) & 0xFF));
    final sent = await remote.send(file, large);
    stdout.writeln('send 3 MB from a file: ok, mark ${sent.length} characters (${took()})');
    final copy = File('${folder.path}/copy.bin');
    await remote.fetch(large, copy);
    stdout.writeln(
      'fetch it back: ${copy.lengthSync() == file.lengthSync() ? 'same size' : 'DIFFERENT SIZE'} (${took()})',
    );
    folder.deleteSync(recursive: true);

    await remote.delete(small);
    await remote.delete(large);
    await remote.delete('check/none-$tag');
    final after = await remote.list('check/');
    stdout.writeln(
      'delete: ${after.any((f) => f.name == small || f.name == large) ? 'STILL THERE' : 'gone'} (${took()})',
    );
  } on RemoteFailure catch (failure) {
    stdout.writeln('FAILED: ${failure.message}${failure.offline ? ' (not reached)' : ''}');
    exit(1);
  }
  exit(0);
}
