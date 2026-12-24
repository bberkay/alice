import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';

import '../app/diagnostics.dart';
import '../app/paths.dart';
import '../library/library.dart';
import 'network.dart';
import 'remote.dart';
import 's3_remote.dart';
import 'setup_code.dart';
import 'sync_engine.dart';

/// Something for a [SyncEngine] to do.
typedef SyncWork = Future<void> Function(SyncEngine engine);

/// Gives [work] an engine for the storage behind [connection] and runs it.
typedef SyncRunner = Future<void> Function(
  Connection connection,
  AppPaths paths, {
  required bool moveBooks,
  required SyncWork work,
  required void Function(String name) onChange,
});

/// Runs [work] away from the screen, in an isolate of its own with its own
/// connection, so that reading goes on undisturbed however much there is to
/// compare or to carry. [onChange] is called here, as the engine changes
/// files there.
Future<void> runApart(
  Connection connection,
  AppPaths paths, {
  required bool moveBooks,
  required SyncWork work,
  required void Function(String name) onChange,
}) async {
  final changes = RawReceivePort((Object? name) => onChange(name as String));
  try {
    await _apart(connection, paths.root.path, moveBooks, work, changes.sendPort);
  } finally {
    changes.close();
  }
}

// Only what can cross to another isolate may be in sight of the function
// that is sent there, which is why it is made here and not above.
Future<void> _apart(Connection connection, String root, bool moveBooks, SyncWork work, SendPort changes) {
  return Isolate.run(() async {
    final remote = S3Remote(connection);
    try {
      await work(SyncEngine(AppPaths(Directory(root)), remote, moveBooks: moveBooks, onChange: changes.send));
    } finally {
      remote.close();
    }
  });
}

Future<void> _whole(SyncEngine engine) => engine.run();
Future<void> _tryOut(SyncEngine engine) => engine.tryOut();
SyncWork _placeOf(String hash) =>
    (engine) => engine.sendPlace(hash);
SyncWork _bookOf(String hash, String format) =>
    (engine) => engine.fetchBook(hash, format);

/// Keeps the library in step with the storage, and so with the other device,
/// whenever there is reason to: when the app starts or comes back to the
/// front, when a book is opened (unless it has only just synced) or closed,
/// when a book is added or removed, and when the app is left or its window
/// closed. While a book is being
/// read, its place alone is sent now and then. Nothing happens in the
/// background.
///
/// Until the device has been given a connection, none of this does anything.
class Syncer extends ChangeNotifier {
  Syncer(
    this.library, {
    Connection? connection,
    this._runner = runApart,
    this._metered = connectionIsMetered,
    this.placeDelay = const Duration(seconds: 20),
  }) {
    _connection = connection ?? _readConnection();
    _lastSynced = _readLast();
    _edits = library.edits.listen(_onEdit);
  }

  final Library library;
  final SyncRunner _runner;
  final Future<bool> Function() _metered;

  /// How long after the reader moves on in a book its place is sent, at the
  /// latest.
  final Duration placeDelay;

  AppPaths get _paths => library.paths;

  Connection? _connection;
  late final StreamSubscription<String> _edits;
  AppLifecycleListener? _lifecycle;
  var _closed = false;

  // One thing at a time is asked of the storage, in the order it came up.
  Future<void> _queue = Future.value();
  Future<void>? _run;
  var _again = false;
  DateTime? _lastRun;

  // What this device has changed and not sent yet.
  final _moved = <String>{};
  Timer? _placesDue;
  Timer? _soon;

  final _fetching = <String, Future<void>>{};

  /// Whether this device has been given a connection.
  bool get connected => _connection != null;

  /// The connection as a code for the other device. See [writeSetupCode].
  String? get setupCode => _connection == null ? null : writeSetupCode(_connection!);

  /// Whether a whole run is under way.
  bool get running => _busy;
  var _busy = false;

  /// When the last whole run that went through ended.
  DateTime? get lastSynced => _lastSynced;
  DateTime? _lastSynced;

  /// Why the last run did not go through, in one line. Null if it did.
  String? get failure => _failure?.message;
  RemoteFailure? _failure;

  /// Whether the last run failed for a reason that waiting will not mend:
  /// not for want of a connection.
  bool get needsAttention => _failure != null && !_failure!.offline;

  /// Whether the book's file is being brought here because it was asked for.
  bool isFetching(String hash) => _fetching.containsKey(hash);

  /// Starts keeping in step: runs once now, and from then on whenever the
  /// app comes to the front or is left.
  void start() {
    _lifecycle ??= AppLifecycleListener(onStateChange: _onLifecycle, onExitRequested: _onExit);
    unawaited(sync());
  }

  /// Runs a whole sync. Asked for while one is under way or waiting, it
  /// makes that one be followed by another.
  Future<void> sync() {
    if (!connected || _closed) return Future.value();
    final run = _run;
    if (run != null) {
      _again = true;
      return run;
    }
    return _run = _queue = _queue.then((_) => _syncWhole()).whenComplete(() {
      _run = null;
      if (_again && !_closed) {
        _again = false;
        unawaited(sync());
      }
    });
  }

  /// Runs a whole sync unless one has just run: for the moments when the
  /// other device may have been read on meanwhile, which come in quick
  /// succession when the app is brought to the front and a book is opened
  /// right away.
  void syncUnlessFresh() {
    final last = _lastRun;
    if (last == null || DateTime.now().difference(last) > freshFor) unawaited(sync());
  }

  /// How long after a whole sync another is not worth asking for.
  static const freshFor = Duration(seconds: 20);

  Future<void> _syncWhole() async {
    final connection = _connection;
    if (connection == null || _closed) return;
    // A whole run sends the places too.
    _placesDue?.cancel();
    _placesDue = null;
    _soon?.cancel();
    _soon = null;
    _moved.clear();
    _lastRun = DateTime.now();
    _busy = true;
    notifyListeners();
    Diagnostics.instance?.mark('sync starts');
    final watch = Stopwatch()..start();
    try {
      final moveBooks = !await _metered();
      await _runner(connection, _paths, moveBooks: moveBooks, work: _whole, onChange: _onChange);
      _lastSynced = DateTime.now();
      _failure = null;
      _noteLast();
    } on RemoteFailure catch (failure) {
      _failure = failure;
    } on FileSystemException catch (failure) {
      _failure = RemoteFailure('A file could not be written (${failure.osError?.message ?? failure.message})');
    } on Object catch (error) {
      // Whatever it was, it must not reach the reader as a crash.
      _failure = RemoteFailure('Sync went wrong ($error)');
    } finally {
      _busy = false;
      Diagnostics.log('SYNC|${watch.elapsedMilliseconds}|${_failure?.message ?? 'ok'}');
      if (!_closed) notifyListeners();
    }
  }

  /// Brings a book's file here now, whatever the connection costs: it was
  /// asked for. Throws [RemoteFailure] if that cannot be done.
  Future<void> fetchBook(BookMeta book) {
    if (library.isHere(book)) return Future.value();
    final connection = _connection;
    if (connection == null) throw const RemoteFailure('This book is on the other device only');
    final running = _fetching[book.hash];
    if (running != null) return running;
    final fetch = _fetch(connection, book);
    _fetching[book.hash] = fetch;
    notifyListeners();
    return fetch;
  }

  Future<void> _fetch(Connection connection, BookMeta book) async {
    final watch = Stopwatch()..start();
    try {
      final work = _bookOf(book.hash, book.format);
      await _runner(connection, _paths, moveBooks: true, work: work, onChange: _onChange);
      Diagnostics.log('FETCHED|${watch.elapsedMilliseconds}|${book.size}');
    } finally {
      _fetching.remove(book.hash)?.ignore();
      if (!_closed) notifyListeners();
    }
  }

  /// Takes the connection that a setup code carries, tries it, and keeps it
  /// if the storage answers. Returns what went wrong, or null.
  Future<String?> connect(String code) async {
    final connection = readSetupCode(code);
    if (connection == null) return 'That is not a setup code';
    try {
      await _runner(connection, _paths, moveBooks: false, work: _tryOut, onChange: (_) {});
    } on RemoteFailure catch (failure) {
      return failure.message;
    } on Object catch (error) {
      return 'That did not work ($error)';
    }
    final file = _paths.connection;
    file.parent.createSync(recursive: true);
    writeWhole(file, jsonEncode(connection.toJson()));
    // Only for the eyes of whoever uses this device. On Windows the folder it
    // is in is closed to other users already.
    if (Platform.isLinux) Process.runSync('chmod', ['600', file.path]);
    // What is remembered of one storage says nothing about another.
    final was = _connection;
    final same =
        was != null &&
        was.endpoint == connection.endpoint &&
        was.bucket == connection.bucket &&
        was.folder == connection.folder;
    if (!same) _forgetRecords();
    _connection = connection;
    _failure = null;
    notifyListeners();
    unawaited(sync());
    return null;
  }

  /// Stops syncing this device. Its books and places stay as they are, here
  /// and in the storage.
  void forget() {
    _connection = null;
    _failure = null;
    _placesDue?.cancel();
    _placesDue = null;
    _soon?.cancel();
    _soon = null;
    _moved.clear();
    if (_paths.connection.existsSync()) insist(_paths.connection.deleteSync);
    _forgetRecords();
    notifyListeners();
  }

  void _forgetRecords() {
    _lastSynced = null;
    for (final file in [_paths.syncRecords, _paths.synced]) {
      if (file.existsSync()) insist(file.deleteSync);
    }
  }

  Connection? _readConnection() {
    try {
      final json = jsonDecode(_paths.connection.readAsStringSync()) as Map<String, dynamic>;
      final connection = Connection.fromJson(json);
      return connection.isComplete ? connection : null;
    } on Object {
      return null;
    }
  }

  /// Written at once and not in passing: [_forgetRecords] may come right
  /// after, and Windows deletes no file that is still being written.
  void _noteLast() {
    try {
      _paths.synced.writeAsStringSync(_lastSynced!.toUtc().toIso8601String());
    } on FileSystemException {
      // Only what the settings page says after the next start is lost.
    }
  }

  DateTime? _readLast() {
    try {
      return DateTime.parse(_paths.synced.readAsStringSync().trim()).toLocal();
    } on Object {
      return null;
    }
  }

  /// A file was put on this device, or changed, by a run.
  void _onChange(String name) {
    if (_closed) return;
    final hash = name.split('/').last.split('.').first;
    if (name.startsWith('meta/') || name.startsWith('state/')) {
      library.refresh([hash]);
    } else {
      library.arrived(hash);
    }
  }

  /// The reader changed something on this device.
  void _onEdit(String name) {
    if (!connected || _closed) return;
    if (name.startsWith('state/')) {
      _moved.add(name.split('/').last.split('.').first);
      final state = _lifecycle == null ? null : WidgetsBinding.instance.lifecycleState;
      if (state != null && state != AppLifecycleState.resumed) {
        // Saved on the way out: later may be too late.
        unawaited(_flush());
      } else {
        // Not put off again by every move: a place is sent this long after
        // the first move that has not been sent.
        _placesDue ??= Timer(placeDelay, _sendPlaces);
      }
    } else {
      // A book added or removed. Several at once make one run.
      _soon?.cancel();
      _soon = Timer(const Duration(seconds: 1), sync);
    }
  }

  void _sendPlaces() {
    _placesDue = null;
    final connection = _connection;
    if (connection == null || _closed || _moved.isEmpty) return;
    if (_run != null) {
      // The run that is waiting or under way may have passed them already.
      _again = true;
      return;
    }
    final hashes = _moved.toList();
    _moved.clear();
    _queue = _queue.then((_) async {
      for (final hash in hashes) {
        Diagnostics.instance?.mark('place goes');
        final watch = Stopwatch()..start();
        try {
          await _runner(connection, _paths, moveBooks: false, work: _placeOf(hash), onChange: _onChange);
          Diagnostics.log('SYNC_PLACE|${watch.elapsedMilliseconds}');
        } on Object {
          // The next whole run sends it.
        }
      }
    });
  }

  void _onLifecycle(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Back in front: the other device may have been read on meanwhile.
      syncUnlessFresh();
    } else {
      // Leaving may be the last thing that happens to the app.
      unawaited(_flush());
    }
  }

  /// The window is being closed. What has not been sent is sent first, if
  /// that can be done in a moment: the next thing may well be that the other
  /// device is picked up.
  Future<AppExitResponse> _onExit() async {
    try {
      await _flush().timeout(const Duration(milliseconds: 2500));
    } on Object {
      // It is sent the next time the app runs.
    }
    return AppExitResponse.exit;
  }

  /// Sends what this device has changed and not sent yet, and nothing more:
  /// the quickest way to leave nothing behind.
  Future<void> _flush() async {
    if (!connected || _closed) return;
    if (_soon != null) unawaited(sync());
    while (_run != null) {
      await _run;
    }
    _placesDue?.cancel();
    _placesDue = null;
    if (_moved.isEmpty) return;
    _sendPlaces();
    await _queue;
  }

  @override
  void dispose() {
    _closed = true;
    _edits.cancel();
    _lifecycle?.dispose();
    _placesDue?.cancel();
    _soon?.cancel();
    super.dispose();
  }
}
