import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

/// Whether this build measures itself. Only builds made with
/// --dart-define=ALICE_DIAGNOSTICS=true do; the app that is read with has none
/// of what is in this file.
const diagnosticsOn = bool.fromEnvironment('ALICE_DIAGNOSTICS');

/// Measures how long things take and how evenly frames come, and writes it to
/// the log as lines starting with "ALICE|", for the tools in tool/ to read.
///
/// Every frame drawn while a book is open is kept, and written out when the
/// book is closed.
///
/// On the desktop it can instead play a script named by ALICE_SCRIPT: one step
/// a line, such as "wait 500", "wheel 53 20", "tap 400 300", "hover 400 4",
/// "press 400 300" (a long press), "drag 300 400 700 400" (with the mouse
/// held down), "shot /tmp/x.png", "record scroll", "dump", "sync" (which
/// waits for a whole sync) and "quit".
class Diagnostics {
  Diagnostics._() {
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    SchedulerBinding.instance.addPersistentFrameCallback(_onFrame);
  }

  /// Null unless [diagnosticsOn].
  static Diagnostics? instance;

  /// Call first thing in main, in place of WidgetsFlutterBinding.ensureInitialized.
  static void start() {
    if (!diagnosticsOn) {
      WidgetsFlutterBinding.ensureInitialized();
      return;
    }
    _ScriptedTouchBinding();
    final started = Timeline.now;
    final diagnostics = instance = Diagnostics._();
    final script = Platform.environment['ALICE_SCRIPT'];
    diagnostics._scripted = script != null;
    WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
      log('FIRST_FRAME|${_since(started)}');
      if (script != null) diagnostics._play(File(script).readAsLinesSync());
    });
  }

  /// Writes a line for the tools to read. Says nothing in the normal build.
  static void log(String line) {
    if (!diagnosticsOn) return;
    // ignore: avoid_print
    print('ALICE|$line');
  }

  static String _since(int start) => ((Timeline.now - start) / 1000).toStringAsFixed(1);

  /// Switches for trying one way of doing a thing against another, without
  /// building the app once for each. On the phone they are read from
  /// "flags.txt" beside the inbox, on the desktop from ALICE_FLAGS.
  Set<String> flags = {...?Platform.environment['ALICE_FLAGS']?.split(',')};

  /// Wrapped around the whole app, so that pictures of it can be taken.
  final boundary = GlobalKey();

  /// How far the text of the book on screen has scrolled. Set by the reader.
  double Function()? position;

  /// How far the library's covers have scrolled, for when no book is open.
  double Function()? libraryPosition;

  /// Called once [flags] have been read, which on the phone is a moment
  /// after the app has started.
  void Function()? onFlags;

  /// Runs a whole sync. Set where the app is put together.
  Future<void> Function()? sync;

  // Opening a book: from the tap to the frame that shows its text.

  String? _opening;
  var _openStart = 0;
  int? _readerBuilt;

  void opening(String title) {
    _opening = title;
    _openStart = Timeline.now;
    _readerBuilt = null;
  }

  // A tap on the page, which brings the bar or sends it away: from the
  // finger leaving the screen to the frame in which the bar starts to move.

  int? _tapStart;
  int? _tapActed;

  /// Called when a finger has left the page after a tap.
  void tapped() => _tapStart = Timeline.now;

  /// Called when the app does what the tap asked for.
  void tapActed() {
    if (_tapStart != null) _tapActed = Timeline.now;
  }

  /// Notes when something happened, counted from the tap that opened the book.
  void mark(String what) => log('MARK|$what|${_since(_openStart)}');

  /// Called while the frame that first shows the book is being built.
  void readerOpened() {
    if (_opening != null) _readerBuilt = Timeline.now;
    if (!_scripted) record('read${++_readings}');
  }

  void readerClosed() {
    if (!_scripted) dump();
  }

  /// Adds the books that are waiting to be added. On the phone they are in
  /// the "inbox" folder of the app's own storage, where tool/measure_phone.py
  /// puts them, and are removed from there; on the desktop they are whatever
  /// books the folder named by ALICE_INBOX holds, which are left alone. [add]
  /// takes a file's path and returns the book's title.
  Future<void> importInbox(Future<String> Function(String path) add) async {
    final Directory inbox;
    if (Platform.isAndroid) {
      final storage = await getExternalStorageDirectory();
      if (storage == null) return;
      final switches = File('${storage.path}/flags.txt');
      if (switches.existsSync()) flags = switches.readAsStringSync().split(RegExp(r'[\s,]+')).toSet();
      inbox = Directory('${storage.path}/inbox')..createSync(recursive: true);
    } else {
      final named = Platform.environment['ALICE_INBOX'];
      if (named == null) return;
      inbox = Directory(named);
    }
    log('FLAGS|${flags.join(',')}');
    onFlags?.call();
    if (flags.contains('library')) {
      // The covers are what is measured: every frame from now until the app
      // is left, which is when the frames are written out.
      record('library');
      AppLifecycleListener(onHide: dump);
    }
    final files = [
      for (final file in inbox.listSync().whereType<File>())
        if (file.path.toLowerCase().endsWith('.epub') || file.path.toLowerCase().endsWith('.pdf')) file,
    ]..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final start = Timeline.now;
      final size = file.lengthSync();
      try {
        final title = await add(file.path);
        log('IMPORTED|${_since(start)}|$size|$title');
      } on Object catch (error) {
        log('IMPORT_FAILED|$size|$error');
      }
      if (Platform.isAndroid) file.deleteSync();
    }
    log('INBOX|${files.length}');
  }

  // What each frame had to do, kept for a while so that a slow frame can be
  // explained once its timing arrives.

  final _work = <int, _Work>{};
  final _pendingNotes = <String>[];

  _Work get _thisFrame {
    final number = WidgetsBinding.instance.platformDispatcher.frameData.frameNumber;
    return _work.putIfAbsent(number, _Work.new);
  }

  bool get _inFrame => SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle;

  /// Called when a block of text is set for the first time.
  void builtText(int characters) {
    if (!_inFrame) return;
    final work = _thisFrame;
    work.blocks++;
    work.characters += characters;
    if (characters > work.longest) work.longest = characters;
  }

  /// Records something that happened, against the frame it shows up in.
  void note(String what) => _inFrame ? _thisFrame.notes.add(what) : _pendingNotes.add(what);

  // Frames.

  /// More than anyone scrolls in one sitting; a bound all the same.
  static const _most = 30000;

  final _frames = <FrameTiming>[];
  final _positions = <(int, double)>[];
  String? _recording;
  var _scripted = false;
  var _readings = 0;
  double? _lastPosition;
  var _travelled = 0.0;

  void _onTimings(List<FrameTiming> timings) {
    final built = _readerBuilt;
    if (built != null) {
      for (final timing in timings) {
        // The frame that was being built when the reader came to be.
        if (timing.timestampInMicroseconds(ui.FramePhase.buildFinish) < built) continue;
        final shown = timing.timestampInMicroseconds(ui.FramePhase.rasterFinish);
        final total = ((shown - _openStart) / 1000).toStringAsFixed(1);
        final build = (timing.buildDuration.inMicroseconds / 1000).toStringAsFixed(1);
        final raster = (timing.rasterDuration.inMicroseconds / 1000).toStringAsFixed(1);
        log('OPEN|$total|$build|$raster|$_opening');
        _opening = null;
        _readerBuilt = null;
        break;
      }
    }
    final acted = _tapActed;
    if (acted != null) {
      for (final timing in timings) {
        if (timing.timestampInMicroseconds(ui.FramePhase.buildFinish) < acted) continue;
        final shown = timing.timestampInMicroseconds(ui.FramePhase.rasterFinish);
        log('TAP|${((shown - _tapStart!) / 1000).toStringAsFixed(1)}');
        _tapStart = null;
        _tapActed = null;
        break;
      }
    }
    for (final timing in timings) {
      final build = timing.buildDuration.inMicroseconds / 1000;
      final raster = timing.rasterDuration.inMicroseconds / 1000;
      if (build < 16 && raster < 16) continue;
      final work = _work[timing.frameNumber];
      final what = work == null
          ? 'unknown'
          : '${work.moved ? 'moving' : 'still'}|${work.blocks}|${work.characters}|${work.longest}|${work.notes.join(', ')}';
      log('SLOW|${_recording ?? '-'}|${build.toStringAsFixed(1)}|${raster.toStringAsFixed(1)}|$what');
    }
    if (_work.length > 2000) _work.clear();
    if (_recording != null && _frames.length < _most) _frames.addAll(timings);
  }

  void _onFrame(Duration _) {
    final now = position?.call() ?? libraryPosition?.call() ?? 0;
    final last = _lastPosition;
    final work = _thisFrame;
    work.moved = last != null && now != last;
    work.notes.addAll(_pendingNotes);
    _pendingNotes.clear();
    if (_recording == null || _positions.length >= _most) {
      _lastPosition = now;
      return;
    }
    if (last != null) _travelled += (now - last).abs();
    _lastPosition = now;
    _positions.add((SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds, _travelled));
  }

  // How long pages on screen were not yet in their final, sharp state.

  final _sincePending = Stopwatch();
  var _pendingTotal = 0;
  var _pendingLongest = 0;

  /// Called once the first screen of a PDF is sharp. The wait for that is
  /// the time to open the book; what is counted from here on is scrolling.
  void pagesDrawn() {
    _sincePending.stop();
    _pendingTotal = 0;
    _pendingLongest = 0;
  }

  /// Called by the PDF reader as the pages on screen become final or stop
  /// being so.
  void pagesPending({required bool pending}) {
    if (pending) {
      if (!_sincePending.isRunning) {
        _sincePending
          ..reset()
          ..start();
      }
    } else if (_sincePending.isRunning) {
      _sincePending.stop();
      final time = _sincePending.elapsedMilliseconds;
      _pendingTotal += time;
      if (time > _pendingLongest) _pendingLongest = time;
    }
  }

  /// Starts keeping every frame and where the text was at it.
  void record(String name) {
    _frames.clear();
    _positions.clear();
    _lastPosition = null;
    _travelled = 0;
    _pendingTotal = 0;
    _pendingLongest = 0;
    _recording = name;
    log('RECORDING|$name');
  }

  /// Writes what was kept since [record] to the log.
  Future<void> dump() async {
    final name = _recording;
    if (name == null) return;
    // The engine hands over timings in batches, up to a second after the frame.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    _recording = null;
    final first = _frames.isEmpty ? 0 : _frames.first.timestampInMicroseconds(ui.FramePhase.vsyncStart);
    const perLine = 25;
    for (var i = 0; i < _frames.length; i += perLine) {
      final chunk = _frames.skip(i).take(perLine).map((frame) {
        final vsync = frame.timestampInMicroseconds(ui.FramePhase.vsyncStart) - first;
        final build = frame.buildDuration.inMicroseconds;
        final raster = frame.rasterDuration.inMicroseconds;
        return '$vsync,$build,$raster,${frame.totalSpan.inMicroseconds}';
      });
      log('DATA|$name|${i ~/ perLine}|${chunk.join(';')}');
      // Leave the log room to keep up.
      if ((i ~/ perLine) % 20 == 19) await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    final firstPosition = _positions.isEmpty ? 0 : _positions.first.$1;
    for (var i = 0; i < _positions.length; i += perLine) {
      final chunk = _positions.skip(i).take(perLine).map((p) => '${p.$1 - firstPosition},${p.$2.round()}');
      log('POS|$name|${i ~/ perLine}|${chunk.join(';')}');
      if ((i ~/ perLine) % 20 == 19) await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    pagesPending(pending: false);
    log('UNFINISHED|$name|$_pendingTotal|$_pendingLongest');
    // Both clocks are the engine's frame time, so the tools can line them up.
    log('BASE|$name|$first|$firstPosition');
    log('END|$name|${_frames.length}|${_positions.length}');
    _frames.clear();
    _positions.clear();
  }

  // The script.

  var _mouseAt = Offset.zero;
  var _mouseAdded = false;
  var _pointer = 100;

  Future<void> _play(List<String> lines) async {
    for (final line in lines) {
      final words = line.trim().split(RegExp(r'\s+'));
      if (words.first.isEmpty || words.first.startsWith('#')) continue;
      double number(int index) => double.parse(words[index]);
      switch (words.first) {
        case 'wait':
          await Future<void>.delayed(Duration(milliseconds: number(1).round()));
        case 'shot':
          await _shoot(words.sublist(1).join(' '));
        case 'hover':
          _hover(Offset(number(1), number(2)));
        case 'wheel':
          // "wheel 53 20 60": twenty notches of 53 pixels, one every 60 ms.
          final pause = Duration(milliseconds: words.length > 3 ? number(3).round() : 25);
          for (var notch = 0; notch < (words.length > 2 ? number(2) : 1); notch++) {
            _hover(_mouseAt);
            _send(PointerScrollEvent(device: 1, position: _mouseAt, scrollDelta: Offset(0, number(1))));
            await Future<void>.delayed(pause);
          }
        case 'tap':
          final at = Offset(number(1), number(2));
          final pointer = _pointer++;
          _send(PointerAddedEvent(position: at));
          _send(PointerDownEvent(pointer: pointer, position: at));
          await Future<void>.delayed(const Duration(milliseconds: 60));
          _send(PointerUpEvent(pointer: pointer, position: at));
          _send(PointerRemovedEvent(position: at));
        case 'press':
          // A finger held down for long enough to count as a long press. It
          // trembles the way a real one does: the screen keeps reporting it,
          // a pixel here or there.
          final at = Offset(number(1), number(2));
          final pointer = _pointer++;
          _send(PointerAddedEvent(position: at));
          _send(PointerDownEvent(pointer: pointer, position: at));
          for (var step = 0; step < 45; step++) {
            await Future<void>.delayed(const Duration(milliseconds: 16));
            final now = at + Offset(step.isEven ? 0.5 : 0, step % 3 == 0 ? 0.5 : 0);
            _send(PointerMoveEvent(pointer: pointer, position: now, delta: const Offset(0.5, 0)));
          }
          _send(PointerUpEvent(pointer: pointer, position: at));
          _send(PointerRemovedEvent(position: at));
        case 'drag':
          // The mouse held down from one place to another, as when selecting text.
          final from = Offset(number(1), number(2));
          final to = Offset(number(3), number(4));
          _hover(from);
          final pointer = _pointer++;
          const mouse = PointerDeviceKind.mouse;
          _send(PointerDownEvent(pointer: pointer, kind: mouse, device: 1, position: from, buttons: kPrimaryButton));
          for (var step = 1; step <= 8; step++) {
            await Future<void>.delayed(const Duration(milliseconds: 16));
            final at = Offset.lerp(from, to, step / 8)!;
            _send(
              PointerMoveEvent(
                pointer: pointer,
                kind: mouse,
                device: 1,
                position: at,
                delta: at - _mouseAt,
                buttons: kPrimaryButton,
              ),
            );
            _mouseAt = at;
          }
          _send(PointerUpEvent(pointer: pointer, kind: mouse, device: 1, position: to));
        case 'record':
          record(words[1]);
        case 'dump':
          await dump();
        case 'sync':
          await sync?.call();
        case 'quit':
          exit(0);
        default:
          log('SCRIPT|unknown step: $line');
      }
    }
  }

  void _send(PointerEvent event) => GestureBinding.instance.handlePointerEvent(event);

  void _hover(Offset at) {
    if (!_mouseAdded) {
      _send(PointerAddedEvent(kind: PointerDeviceKind.mouse, device: 1, position: at));
      _mouseAdded = true;
    }
    _send(PointerHoverEvent(kind: PointerDeviceKind.mouse, device: 1, position: at, delta: at - _mouseAt));
    _mouseAt = at;
  }

  Future<void> _shoot(String path) async {
    await WidgetsBinding.instance.endOfFrame;
    final object = boundary.currentContext?.findRenderObject();
    if (object is! RenderRepaintBoundary) return;
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final image = await object.toImage(pixelRatio: view.devicePixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    log('SHOT|$path');
  }
}

/// The app's link to the engine in the measuring build. A touch made by a
/// script through adb arrives without saying what made it, and text can only
/// be selected by something known to be a finger. Here such touches count as
/// the fingers they stand in for.
class _ScriptedTouchBinding extends WidgetsFlutterBinding {
  @override
  void handlePointerEvent(PointerEvent event) {
    final finger = event.kind == PointerDeviceKind.unknown;
    super.handlePointerEvent(finger ? event.copyWith(kind: PointerDeviceKind.touch) : event);
  }
}

/// What one frame had to do.
class _Work {
  var blocks = 0;
  var characters = 0;
  var longest = 0;
  var moved = false;
  final notes = <String>[];
}
