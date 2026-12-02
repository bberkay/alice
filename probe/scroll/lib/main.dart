// Scroll probe: measures how smoothly real books scroll on the phone.
//
// The home screen is split in two halves so it can be driven with
// `adb shell input tap` without knowing the layout: the left half runs the
// scenario shown, the right half moves on to the next one. A scenario starts
// recording frame times once its content has settled, and BACK ends it and
// writes the frame times to logcat, where the harness on the desktop reads
// them (see tool/run_probe.py).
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

class Scenario {
  const Scenario(this.id, this.kind, this.asset, {this.selection = true});

  final String id;
  final Kind kind;
  final String asset;

  /// Whether the text is selectable, as it will be in the reader.
  final bool selection;
}

const scenarios = <Scenario>[
  Scenario('epub_sel', Kind.epub, 'assets/books/epub_tr.json'),
  Scenario('epub_plain', Kind.epub, 'assets/books/epub_tr.json', selection: false),
  Scenario('epub_long', Kind.epub, 'assets/books/epub_long.json'),
  Scenario('pdf_scan', Kind.pdf, 'assets/books/pdf_scan.pdf'),
  Scenario('pdf_scan2', Kind.pdf, 'assets/books/pdf_scan2.pdf'),
  Scenario('pdf_text', Kind.pdf, 'assets/books/pdf_text.pdf'),
];

void log(String line) {
  // ignore: avoid_print
  print('LEAFPROBE|$line');
}

/// Collects the engine's frame timings between [start] and [stopAndDump].
class Recorder {
  Recorder() {
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  final _frames = <FrameTiming>[];
  bool _recording = false;

  void _onTimings(List<FrameTiming> timings) {
    if (_recording) _frames.addAll(timings);
  }

  void start() {
    _frames.clear();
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
    log('END|$id|${_frames.length}');
    _frames.clear();
  }
}

late final Recorder recorder;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  recorder = Recorder();
  runApp(const ProbeApp());
}

class ProbeApp extends StatelessWidget {
  const ProbeApp({super.key});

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
      log('INFO|dpr=${view.devicePixelRatio}|size=${view.physicalSize}|refresh=${view.display.refreshRate}');
      _announce();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _run,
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

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    await recorder.stopAndDump(probeId);
    if (mounted) Navigator.of(context).pop();
  }

  Widget probeScope(Widget child) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish();
      },
      child: child,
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

  @override
  String get probeId => widget.scenario.id;

  @override
  void initState() {
    super.initState();
    _load();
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
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _blocks;
    Widget body = const SizedBox.expand();
    if (blocks != null) {
      body = ListView.builder(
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

  @override
  String get probeId => widget.scenario.id;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  /// Copies the bundled PDF to a real file, since the reader will open files.
  Future<void> _prepare() async {
    final directory = await getApplicationSupportDirectory();
    final file = File('${directory.path}/${widget.scenario.id}.pdf');
    if (!file.existsSync()) {
      final data = await rootBundle.load(widget.scenario.asset);
      await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
    }
    if (mounted) setState(() => _path = file.path);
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
                  params: PdfViewerParams(
                    backgroundColor: _paper,
                    layoutStrategy: const SequentialPagesLayout(fitMode: PdfFitMode.fill, margin: 0),
                    pageDropShadow: null,
                    onViewerReady: (document, controller) {
                      log('PDF|$probeId|pages=${document.pages.length}');
                      contentReady(settle: const Duration(seconds: 5));
                    },
                  ),
                ),
        ),
      ),
    );
  }
}
