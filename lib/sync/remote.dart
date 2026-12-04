import 'dart:io';
import 'dart:typed_data';

/// A file as the storage lists it. The mark changes whenever the file's
/// content does, which is all it is used for.
typedef RemoteFile = ({String name, int size, String mark});

/// Why the storage could not be used.
class RemoteFailure implements Exception {
  const RemoteFailure(this.message, {this.offline = false, this.missing = false});

  final String message;

  /// Whether the storage could not be reached at all, as opposed to having
  /// been reached and having refused.
  final bool offline;

  /// Whether it was reached and does not have the file that was asked for.
  final bool missing;

  @override
  String toString() => message;
}

/// The place where the books are kept besides this device. Files there have
/// the same names as in Feather's own folder: a book's details are in "meta/",
/// under its fingerprint, and so on.
///
/// There is one such place, a Backblaze B2 bucket; it sits behind this so
/// that another can take its place, and so that tests need none.
abstract class Remote {
  /// The files whose names start with [folder], such as "state/".
  Future<List<RemoteFile>> list(String folder);

  /// The content of a small file, or null if there is no such file.
  Future<Uint8List?> read(String name);

  /// Writes a small file and returns its mark.
  Future<String> write(String name, List<int> bytes);

  /// Copies a file of any size into [into], which is written as the bytes
  /// come: until this returns, it is not the whole file.
  Future<void> fetch(String name, File into);

  /// Copies [from], of any size, to the storage and returns its mark.
  /// [sha256] is the file's fingerprint, where it is known already.
  Future<String> send(File from, String name, {String? sha256});

  /// Removes a file. Removing one that is not there is not an error.
  Future<void> delete(String name);

  /// Lets go of the connection.
  void close();
}
