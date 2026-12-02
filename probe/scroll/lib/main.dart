// Scroll probe: measures how smoothly real books scroll on the phone.
//
// The home screen is split in two halves so it can be driven with
// `adb shell input tap` without knowing the layout: the left half runs the
// scenario shown, the right half moves on to the next one. A scenario starts
// recording once its content has settled, and BACK ends it and writes what it
// recorded to logcat, where the harness on the desktop reads it (see
// tool/run_probe.py): the engine's frame times, and where the content was at
// every frame, which shows how far each swipe carried it. A tap in the top
// left corner marks the start of the next swipe pattern.
//
// A long press on the left half of the home screen sends a few sentences to
// the translation service and logs how long each answer took.
//
// On the desktop there is no adb, so the probe drives itself: the environment
// variable PROBE_AUTO names a scenario to open at once, and PROBE_SCROLL=1
// keeps an EPUB scrolling up and down. It then also logs every change of the
// window's size and a line twice a second that shows frames are still drawn
// (see tool/desktop_check.py).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

const _paper = Color(0xFFFBFAF7);
const _ink = Color(0xFF1A1D1B);

const _bodyStyle = TextStyle(fontFamily: 'Literata', fontSize: 18, height: 1.65, color: _ink);
const _headingStyle = TextStyle(
  fontFamily: 'Literata',
  fontSize: 26,
  height: 1.25,
  fontWeight: FontWeight.w600,
  color: _ink,
);

enum Kind { epub, pdf }

/// How sharp a PDF page is drawn before it is shown.
enum Drawing {
  /// pdfrx's own choice: every page at 200 dpi, whatever the screen needs.
  library,

  /// As sharp as the screen shows at fit-to-width, in one pass.
  screen,

  /// A rough page at a third of that first, then the part on screen sharp.
  roughFirst,
}

class Scenario {
  const Scenario(this.id, this.kind, this.asset, {this.selection = true, this.drawing = Drawing.screen});

  final String id;
  final Kind kind;
  final String asset;
  final Drawing drawing;

  /// Whether the text is selectable, as it will be in the reader. Turning it
  /// off made no measurable difference to scrolling (results/RESULTS.md).
  final bool selection;
}

const scenarios = <Scenario>[
  Scenario('epub_sel', Kind.epub, 'assets/books/epub_tr.json'),
  Scenario('epub_long', Kind.epub, 'assets/books/epub_long.json'),
  Scenario('pdf_scan', Kind.pdf, 'assets/books/pdf_scan.pdf'),
  // The same slow scan three ways, to compare by eye and by the numbers.
  Scenario('pdf_scan2_old', Kind.pdf, 'assets/books/pdf_scan2.pdf', drawing: Drawing.library),
  Scenario('pdf_scan2', Kind.pdf, 'assets/books/pdf_scan2.pdf'),
  Scenario('pdf_scan2_rough', Kind.pdf, 'assets/books/pdf_scan2.pdf', drawing: Drawing.roughFirst),
  Scenario('pdf_text', Kind.pdf, 'assets/books/pdf_text.pdf'),
];

/// Build with --dart-define=TIME_RENDERING=true to time PDFium on its own
/// before a PDF scenario opens. It delays the scenario by several seconds.
const _timeRenderingFirst = bool.fromEnvironment('TIME_RENDERING');

const _sentences = [
  'Call me Ishmael.',
  'It is a way I have of driving off the spleen and regulating the circulation.',
  'There now is your insular city of the Manhattoes, belted round by wharves.',
  'Right and left, the streets take you waterward.',
  'Whenever I find myself growing grim about the mouth, I account it high time to get to sea.',
];

final _auto = Platform.environment['PROBE_AUTO'];
final _autoScroll = Platform.environment['PROBE_SCROLL'] == '1';

void log(String line) {
  // ignore: avoid_print
  print('LEAFPROBE|$line');
}

/// Collects the engine's frame timings and the content's position at every
/// frame between [start] and [stopAndDump].
class Recorder {
  Recorder() {
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    SchedulerBinding.instance.addPersistentFrameCallback(_onFrame);
  }

  final _frames = <FrameTiming>[];
  final _positions = <(int, double, double)>[];
  final _marks = <int>[];
  bool _recording = false;

  // Where the content is, in logical pixels. Set by the scenario on screen.
  double _x = 0;
  double _y = 0;
  double? _lastY;
  double _travelled = 0;

  /// Frames started and frames fully drawn since the app started.
  var built = 0;
  var drawn = 0;

  /// The slowest build and raster among the frames drawn since last asked, in milliseconds.
  var _worstBuild = 0.0;
  var _worstRaster = 0.0;

  (double, double) takeWorst() {
    final worst = (_worstBuild, _worstRaster);
    _worstBuild = 0;
    _worstRaster = 0;
    return worst;
  }

  void _onTimings(List<FrameTiming> timings) {
    drawn += timings.length;
    for (final timing in timings) {
      final build = timing.buildDuration.inMicroseconds / 1000;
      final raster = timing.rasterDuration.inMicroseconds / 1000;
      if (build > _worstBuild) _worstBuild = build;
      if (raster > _worstRaster) _worstRaster = raster;
    }
    if (_recording) _frames.addAll(timings);
  }

  void _onFrame(Duration _) {
    built++;
    if (!_recording) return;
    final time = SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
    _positions.add((time, _travelled, _x));
  }

  /// Reports the content's position. Called by the scenario as it scrolls.
  void moved(double x, double y) {
    final last = _lastY;
    if (last != null) _travelled += (y - last).abs();
    _lastY = y;
    _x = x;
    _y = y;
  }

  double get y => _y;

  /// Called when a new pattern starts, for scenarios that keep their own counts.
  VoidCallback? onMark;

  /// Starts a new segment: positions from here on belong to the next pattern.
  void mark() {
    if (!_recording) return;
    _marks.add(_positions.length);
    onMark?.call();
  }

  void start() {
    _frames.clear();
    _positions.clear();
    _marks.clear();
    _travelled = 0;
    _recording = true;
  }

  Future<void> stopAndDump(String id) async {
    // The engine delivers timings in batches, up to a second after the frame.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    _recording = false;
    final first = _frames.isEmpty ? 0 : _frames.first.timestampInMicroseconds(FramePhase.vsyncStart);
    const perLine = 25;
    for (var i = 0; i < _frames.length; i += perLine) {
      final chunk = _frames.skip(i).take(perLine).map((f) {
        final vsync = f.timestampInMicroseconds(FramePhase.vsyncStart) - first;
        return '$vsync,${f.buildDuration.inMicroseconds},${f.rasterDuration.inMicroseconds},${f.totalSpan.inMicroseconds}';
      });
      log('DATA|$id|${i ~/ perLine}|${chunk.join(';')}');
      // Leave logcat room to keep up.
      if ((i ~/ perLine) % 20 == 19) await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    final firstPosition = _positions.isEmpty ? 0 : _positions.first.$1;
    for (var i = 0; i < _positions.length; i += perLine) {
      final chunk = _positions.skip(i).take(perLine).map((p) {
        return '${p.$1 - firstPosition},${p.$2.round()},${(p.$3 * 10).round()}';
      });
      log('POS|$id|${i ~/ perLine}|${chunk.join(';')}');
      if ((i ~/ perLine) % 20 == 19) await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    // Both clocks are the engine's vsync time, so the harness can line them up.
    log('BASE|$id|$first|$firstPosition|${_marks.join(',')}');
    log('END|$id|${_frames.length}|${_positions.length}');
    _frames.clear();
    _positions.clear();
    _marks.clear();
    _lastY = null;
  }
}

late final Recorder recorder;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Needed because the PDF scenarios time PDFium before any viewer exists.
  pdfrxFlutterInitialize();
  recorder = Recorder();
  runApp(const ProbeApp());
}

class ProbeApp extends StatefulWidget {
  const ProbeApp({super.key});

  @override
  State<ProbeApp> createState() => _ProbeAppState();
}

class _ProbeAppState extends State<ProbeApp> with WidgetsBindingObserver {
  String? _lastMetrics;
  Timer? _alive;

  @override
  void initState() {
    super.initState();
    if (_auto == null) return;
    WidgetsBinding.instance.addObserver(this);
    _alive = Timer.periodic(const Duration(milliseconds: 500), (_) {
      final (build, raster) = recorder.takeWorst();
      log('ALIVE|${recorder.built}|${recorder.drawn}|${build.toStringAsFixed(1)}|${raster.toStringAsFixed(1)}');
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _alive?.cancel();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final size = view.physicalSize;
    final metrics = '${size.width.round()}x${size.height.round()}|${view.devicePixelRatio}';
    if (metrics == _lastMetrics) return;
    _lastMetrics = metrics;
    log('METRICS|$metrics');
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(scaffoldBackgroundColor: _paper),
      home: const Home(),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  var _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final view = View.of(context);
      final size = view.physicalSize;
      log('INFO|${size.width.round()}x${size.height.round()}|dpr=${view.devicePixelRatio}|refresh=${view.display.refreshRate}');
      _announce();
      final auto = scenarios.indexWhere((scenario) => scenario.id == _auto);
      if (auto >= 0) {
        setState(() => _index = auto);
        _run();
      }
    });
  }

  void _announce() => log('HOME|$_index|${scenarios[_index].id}');

  Future<void> _run() async {
    final scenario = scenarios[_index];
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => scenario.kind == Kind.epub ? EpubScreen(scenario) : PdfScreen(scenario),
      ),
    );
    _announce();
  }

  void _next() {
    setState(() => _index = (_index + 1) % scenarios.length);
    _announce();
  }

  /// Asks the translation service the way Leaf will: one request at a time.
  Future<void> _checkTranslation() async {
    final client = HttpClient();
    for (final sentence in _sentences) {
      final watch = Stopwatch()..start();
      try {
        final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
          'client': 'gtx',
          'sl': 'auto',
          'tl': 'tr',
          'dt': 't',
          'q': sentence,
        });
        final request = await client.getUrl(uri);
        final response = await request.close();
        final body = await response.transform(utf8.decoder).join();
        var text = '';
        if (response.statusCode == 200) {
          final parts = (jsonDecode(body) as List<dynamic>)[0] as List<dynamic>;
          text = [for (final part in parts) (part as List<dynamic>)[0] as String].join();
        }
        log('TRANSLATE|${response.statusCode}|${watch.elapsedMilliseconds}|$text');
      } on Object catch (error) {
        log('TRANSLATE|error|${watch.elapsedMilliseconds}|$error');
      }
    }
    client.close();
    log('TRANSLATE|done');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _run,
              onLongPress: _checkTranslation,
              child: Center(child: Text('RUN\n${scenarios[_index].id}', textAlign: TextAlign.center)),
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _next,
              child: const Center(child: Text('NEXT')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared start and finish handling for a scenario screen.
mixin Probe<T extends StatefulWidget> on State<T> {
  String get probeId;

  var _contentReady = false;
  var _finishing = false;

  /// Call once the content is on screen. Recording starts after [settle].
  void contentReady({Duration settle = const Duration(seconds: 3)}) {
    if (_contentReady) return;
    _contentReady = true;
    Future<void>.delayed(settle, () {
      if (!mounted) return;
      recorder.start();
      log('READY|$probeId');
    });
  }

  /// Called once when the run ends, before the recording is written out.
  void beforeDump() {}

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    beforeDump();
    await recorder.stopAndDump(probeId);
    if (mounted) Navigator.of(context).pop();
  }

  Widget probeScope(Widget child) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish();
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          final size = MediaQuery.sizeOf(context);
          if (event.position.dx < size.width * 0.3 && event.position.dy < size.height * 0.14) recorder.mark();
        },
        child: child,
      ),
    );
  }
}

class Block {
  Block(this.kind, this.runs);

  factory Block.fromJson(Map<String, dynamic> json) {
    return Block(json['k'] as String, [
      for (final run in json['r'] as List<dynamic>) ((run as List<dynamic>)[0] as String, run[1] as int),
    ]);
  }

  final String kind;

  /// Text with its style flags: 1 is italic, 2 is bold.
  final List<(String, int)> runs;

  bool get isHeading => kind.startsWith('h');

  TextSpan span() {
    return TextSpan(
      children: [
        for (final (text, flags) in runs)
          TextSpan(
            text: text,
            style: flags == 0
                ? null
                : TextStyle(
                    fontStyle: flags & 1 != 0 ? FontStyle.italic : null,
                    fontWeight: flags & 2 != 0 ? FontWeight.w700 : null,
                  ),
          ),
      ],
    );
  }
}

class EpubScreen extends StatefulWidget {
  const EpubScreen(this.scenario, {super.key});

  final Scenario scenario;

  @override
  State<EpubScreen> createState() => _EpubScreenState();
}

class _EpubScreenState extends State<EpubScreen> with Probe {
  List<Block>? _blocks;
  final _scroll = ScrollController();

  @override
  String get probeId => widget.scenario.id;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => recorder.moved(0, _scroll.offset));
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final text = await rootBundle.loadString(widget.scenario.asset);
    final json = jsonDecode(text) as Map<String, dynamic>;
    final blocks = [
      for (final block in json['blocks'] as List<dynamic>) Block.fromJson(block as Map<String, dynamic>),
    ];
    if (!mounted) return;
    setState(() => _blocks = blocks);
    log('EPUB|$probeId|blocks=${blocks.length}');
    WidgetsBinding.instance.addPostFrameCallback((_) => contentReady());
    if (_autoScroll) _scrollForever();
  }

  /// Keeps the text moving, so the desktop check can resize a busy window.
  Future<void> _scrollForever() async {
    await Future<void>.delayed(const Duration(seconds: 4));
    while (mounted && _scroll.hasClients) {
      for (final distance in [6000.0, -6000.0]) {
        if (!mounted || !_scroll.hasClients) return;
        await _scroll.animateTo(
          _scroll.offset + distance,
          duration: const Duration(seconds: 5),
          curve: Curves.linear,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _blocks;
    Widget body = const SizedBox.expand();
    if (blocks != null) {
      body = ListView.builder(
        controller: _scroll,
        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
        itemCount: blocks.length,
        itemBuilder: (context, index) {
          final block = blocks[index];
          return Padding(
            padding: EdgeInsets.only(top: block.isHeading ? 12 : 0, bottom: block.isHeading ? 20 : 14),
            child: Text.rich(block.span(), style: block.isHeading ? _headingStyle : _bodyStyle),
          );
        },
      );
      if (widget.scenario.selection) body = SelectionArea(child: body);
    }
    return probeScope(Scaffold(backgroundColor: _paper, body: SafeArea(child: body)));
  }
}

class PdfScreen extends StatefulWidget {
  const PdfScreen(this.scenario, {super.key});

  final Scenario scenario;

  @override
  State<PdfScreen> createState() => _PdfScreenState();
}

class _PdfScreenState extends State<PdfScreen> with Probe {
  String? _path;
  final _controller = PdfViewerController();

  // How long pages on screen were not yet in their final, sharp state: in
  // total and the longest single stretch, per swipe pattern, in milliseconds.
  final _sinceShown = Stopwatch();
  final _unfinished = <(int, int)>[];
  int? _unfinishedSince;
  var _total = 0;
  var _longest = 0;
  var _firstSharpLogged = false;

  @override
  String get probeId => widget.scenario.id;

  @override
  void initState() {
    super.initState();
    _controller.visibleRenderState.addListener(_onRenderState);
    recorder.onMark = _closeBucket;
    _prepare();
  }

  void _onRenderState() {
    final now = _sinceShown.elapsedMilliseconds;
    final state = _controller.visibleRenderState.value;
    if (state == PdfVisibleRenderState.pending) {
      _unfinishedSince ??= now;
      return;
    }
    _closeStretch(now);
    if (state == PdfVisibleRenderState.ready && !_firstSharpLogged) {
      _firstSharpLogged = true;
      log('DRAWN|$probeId|ms=$now');
    }
  }

  void _closeStretch(int now) {
    final since = _unfinishedSince;
    if (since == null) return;
    _total += now - since;
    if (now - since > _longest) _longest = now - since;
    _unfinishedSince = null;
  }

  /// Ends the counts for one pattern and starts them for the next.
  void _closeBucket() {
    final now = _sinceShown.elapsedMilliseconds;
    final stillUnfinished = _unfinishedSince != null;
    _closeStretch(now);
    _unfinished.add((_total, _longest));
    _total = 0;
    _longest = 0;
    if (stillUnfinished) _unfinishedSince = now;
  }

  @override
  void beforeDump() {
    _closeBucket();
    // The first entry is the time before the first pattern started.
    log('UNFINISHED|$probeId|${_unfinished.map((b) => '${b.$1}:${b.$2}').join(';')}');
  }

  /// Pixels per PDF point that make [page] sharp at fit-to-width.
  double _screenScale(BuildContext context, PdfPage page, PdfViewerController controller) {
    final pixels = controller.viewSize.width * MediaQuery.devicePixelRatioOf(context);
    // A hair over, so rounding never makes the viewer ask for a second pass.
    return 1.02 * pixels / page.width;
  }

  /// Copies the bundled PDF to a real file, since the reader will open files.
  Future<void> _prepare() async {
    final directory = await getApplicationSupportDirectory();
    final file = File('${directory.path}/${widget.scenario.asset.split('/').last}');
    if (!file.existsSync()) {
      final data = await rootBundle.load(widget.scenario.asset);
      await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
    }
    if (_timeRenderingFirst) await _timeRendering(file.path);
    if (!mounted) return;
    _sinceShown.start();
    setState(() => _path = file.path);
  }

  /// Times PDFium alone: opening the file, then drawing pages at the screen's
  /// width and at a quarter of it, each on pages not drawn before.
  Future<void> _timeRendering(String path) async {
    if (!mounted) return;
    final width = View.of(context).physicalSize.width;
    final watch = Stopwatch()..start();
    final document = await PdfDocument.openFile(path);
    log('OPEN|$probeId|ms=${watch.elapsedMilliseconds}|pages=${document.pages.length}');
    Future<void> draw(int number, double targetWidth, String label) async {
      if (number > document.pages.length) return;
      final page = document.pages[number - 1];
      watch.reset();
      final image = await page.render(fullWidth: targetWidth, fullHeight: targetWidth * page.height / page.width);
      log('RENDER|$probeId|$label|page=$number|ms=${watch.elapsedMilliseconds}|${image?.width}x${image?.height}');
      image?.dispose();
    }

    for (final number in [5, 6, 7]) {
      await draw(number, width / 4, 'quarter');
    }
    for (final number in [8, 9, 10]) {
      await draw(number, width, 'full');
    }
    await document.dispose();
  }

  void _onMoved() {
    if (!_controller.isReady) return;
    final zoom = _controller.currentZoom;
    final visible = _controller.visibleRect;
    recorder.moved(visible.left * zoom, visible.top * zoom);
  }

  @override
  void dispose() {
    _controller.removeListener(_onMoved);
    _controller.visibleRenderState.removeListener(_onRenderState);
    recorder.onMark = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final path = _path;
    return probeScope(
      Scaffold(
        backgroundColor: _paper,
        body: SafeArea(
          child: path == null
              ? const SizedBox.expand()
              : PdfViewer.file(
                  path,
                  controller: _controller,
                  params: PdfViewerParams(
                    backgroundColor: _paper,
                    layoutStrategy: const SequentialPagesLayout(fitMode: PdfFitMode.fill, margin: 0),
                    pageDropShadow: null,
                    // The same fling as the EPUB list, and no sideways give at the edges.
                    scrollPhysics: const ClampingScrollPhysics(),
                    getPageRenderingScale: switch (widget.scenario.drawing) {
                      Drawing.library => null,
                      Drawing.screen => (context, page, controller, _) => _screenScale(context, page, controller),
                      Drawing.roughFirst => (context, page, controller, _) => _screenScale(context, page, controller) / 3,
                    },
                    onViewerReady: (document, controller) {
                      final view = controller.viewSize;
                      final content = controller.documentSize;
                      log(
                        'PDF|$probeId|zoom=${controller.currentZoom.toStringAsFixed(4)}'
                        '|min=${controller.minScale.toStringAsFixed(4)}'
                        '|view=${view.width.round()}x${view.height.round()}'
                        '|document=${content.width.toStringAsFixed(1)}x${content.height.round()}',
                      );
                      controller.addListener(_onMoved);
                      contentReady(settle: const Duration(seconds: 5));
                    },
                  ),
                ),
        ),
      ),
    );
  }
}
