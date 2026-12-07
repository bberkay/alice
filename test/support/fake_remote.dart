import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:alice/sync/remote.dart';
import 'package:alice/sync/sync_engine.dart';
import 'package:alice/sync/syncer.dart';

/// Runs what a [Syncer] wants done right here, against [remote], instead of
/// in an isolate of its own against the real storage.
SyncRunner runHere(Remote remote) {
  return (connection, paths, {required moveBooks, required work, required onChange}) {
    return work(SyncEngine(paths, remote, moveBooks: moveBooks, onChange: onChange));
  };
}

/// A storage that lives in memory, for tests. It can be taken offline, and
/// counts what is asked of it.
class FakeRemote implements Remote {
  final files = <String, Uint8List>{};
  var offline = false;
  final sent = <String>[];
  final fetched = <String>[];
  final deleted = <String>[];
  var lists = 0;
  var reads = 0;

  /// Called when a small file is read, before the answer is given.
  void Function(String name)? onRead;

  /// Fails every request after this many more, as when a connection drops
  /// in the middle of a sync.
  int? failAfter;

  /// While set, the storage is reached and answers every request with this.
  RemoteFailure? refusal;

  /// While set, a file that is written is not answered for until this
  /// completes, as over a connection that has stopped moving.
  Completer<void>? hold;

  /// How many writes are being held.
  var waiting = 0;

  void _reach() {
    if (offline) throw const RemoteFailure('No connection', offline: true);
    if (refusal != null) throw refusal!;
    final left = failAfter;
    if (left != null) {
      if (left <= 0) throw const RemoteFailure('The connection broke off', offline: true);
      failAfter = left - 1;
    }
  }

  static String markOf(List<int> bytes) => md5.convert(bytes).toString();

  @override
  Future<List<RemoteFile>> list(String folder) async {
    _reach();
    lists++;
    return [
      for (final entry in files.entries)
        if (entry.key.startsWith(folder)) (name: entry.key, size: entry.value.length, mark: markOf(entry.value)),
    ];
  }

  @override
  Future<Uint8List?> read(String name) async {
    _reach();
    reads++;
    final bytes = files[name];
    onRead?.call(name);
    return bytes;
  }

  @override
  Future<String> write(String name, List<int> bytes) async {
    _reach();
    final hold = this.hold;
    if (hold != null) {
      waiting++;
      await hold.future;
      waiting--;
    }
    sent.add(name);
    files[name] = Uint8List.fromList(bytes);
    return markOf(bytes);
  }

  @override
  Future<void> fetch(String name, File into) async {
    _reach();
    final bytes = files[name];
    if (bytes == null) throw const RemoteFailure('The storage has no such file', missing: true);
    fetched.add(name);
    into.writeAsBytesSync(bytes);
  }

  @override
  void close() {}

  @override
  Future<String> send(File from, String name, {String? sha256}) async {
    _reach();
    sent.add(name);
    final bytes = from.readAsBytesSync();
    files[name] = bytes;
    return markOf(bytes);
  }

  @override
  Future<void> delete(String name) async {
    _reach();
    deleted.add(name);
    files.remove(name);
  }
}
