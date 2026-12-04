import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../app/diagnostics.dart';
import '../app/paths.dart';
import '../app/settings.dart';
import '../app/theme.dart';
import '../book/model.dart';
import '../library/library.dart';
import '../reader/contents_panel.dart';
import '../reader/glide.dart';
import '../reader/reader_frame.dart';
import 'pdf_glide.dart';
import 'pdf_place.dart';
import '../translate/translating.dart';
import '../translate/translation_cache.dart';
import '../translate/translator.dart';

/// A PDF, open for reading: its pages as one scroll, each as wide as the
/// screen, inside the same [ReaderFrame] as any other book.
class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({
    super.key,
    required this.library,
    required this.settings,
    required this.translator,
    required this.meta,
    required this.file,
  });

  /// The widest a page is shown, on a wide window.
  static const maxPageWidth = 900.0;

  final Library library;
  final Settings settings;
  final Translator translator;
  final BookMeta meta;
  final File file;

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> with WidgetsBindingObserver {
  final _frame = GlobalKey<ReaderFrameState>();
  final _controller = PdfViewerController();
  final _glide = PdfGlide();
  final _progress = ValueNotifier<double>(0);
  final _place = ValueNotifier<String?>(null);
  final _backStack = <Position>[];
  late final _translating = Translating(
    widget.translator,
    TranslationCache(widget.library.paths.translationFile(widget.meta.hash)),
  );
  late Position _position;
  late Position _saved;
  var _contents = const <TocEntry>[];
  var _ready = false;
  var _drawn = false;
  Timer? _settle;
  late final StreamSubscription<String> _arrivals;

  // A picture of the screen as it was last left. A slow scan takes a second
  // or two to draw; until it has, the reader looks at this.
  final _pages = GlobalKey();
  Timer? _pictureDue;
  var _takingPicture = false;
  var _leaving = false;
  _Picture? _picture;
  var _pictureShown = false;

  Directory get _folder => widget.library.paths.parsedFolder(widget.meta.hash);
  File get _pictureFile => File('${_folder.path}/last.png');
  File get _pictureNote => File('${_folder.path}/last.json');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final library = widget.library;
    final hash = widget.meta.hash;
    final state = library.stateOf(hash);
    _position = state?.position ?? Position.start;
    _saved = _position;
    _arrivals = library.arrivals.where((arrived) => arrived == hash).listen((_) => _follow());
    // The book was read on on the other device since it was last open here.
    final was = library.takePrevious(hash);
    if (was != null && state != null && placesDiffer(was.position, state.position)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _backStack.add(was.position);
        _frame.currentState?.offerBack(from: state.device);
      });
    }
    _picture = _Picture.read(_pictureNote);
    _pictureShown = _picture != null && !placesDiffer(_picture!.position, _position);
    _controller.visibleRenderState.addListener(_onDrawn);
    final diagnostics = Diagnostics.instance;
    diagnostics?.readerOpened();
    diagnostics?.mark('place ${_position.chapter} ${_position.offset}');
    diagnostics?.position = () => _ready ? _controller.visibleRect.top * _controller.currentZoom : 0;
  }

  /// Goes to the place that has just come from the other device, where the
  /// book was read on while it lay open here, and offers the way back.
  void _follow() {
    final library = widget.library;
    final state = library.stateOf(widget.meta.hash);
    library.takePrevious(widget.meta.hash);
    if (state == null || !placesDiffer(state.position, _position)) return;
    Diagnostics.log('FOLLOWED|${state.device}');
    _backStack.add(_position);
    // Arriving there is not reading: it must not count as this device's place.
    _position = state.position;
    _saved = state.position;
    if (_pictureShown) setState(() => _pictureShown = false);
    _show(state.position);
    _frame.currentState?.offerBack(from: state.device);
  }

  @override
  void dispose() {
    _arrivals.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _controller.visibleRenderState.removeListener(_onDrawn);
    if (_ready) _controller.removeListener(_onMoved);
    Diagnostics.instance?.position = null;
    Diagnostics.instance?.mark('left at ${_position.chapter} ${_position.offset}');
    Diagnostics.instance?.readerClosed();
    _settle?.cancel();
    _pictureDue?.cancel();
    _save();
    _translating.dispose();
    _progress.dispose();
    _place.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Leaving the app may be the last thing that happens to it.
    if (state != AppLifecycleState.resumed) _save();
  }

  void _onReady(PdfDocument document, PdfViewerController controller) {
    _ready = true;
    Diagnostics.instance?.mark('pdf ready');
    _show(_position);
    controller.addListener(_onMoved);
    _onMoved();
    _loadContents(document);
  }

  void _onDrawn() {
    final state = _controller.visibleRenderState.value;
    Diagnostics.instance?.pagesPending(pending: state == PdfVisibleRenderState.pending);
    if (state != PdfVisibleRenderState.ready) return;
    _planPicture();
    if (_drawn) return;
    _drawn = true;
    Diagnostics.instance?.mark('pdf drawn');
    Diagnostics.instance?.pagesDrawn();
    // The real pages are there: the picture of them has done its work.
    if (_pictureShown) setState(() => _pictureShown = false);
  }

  /// Takes a picture of the pages once they have been at rest for a moment.
  void _planPicture() {
    _pictureDue?.cancel();
    _pictureDue = Timer(const Duration(milliseconds: 600), () async {
      final snapped = await _snap();
      if (snapped != null) await _keep(snapped.$1, snapped.$2);
    });
  }

  /// A picture of the pages as they are now, with what it shows. Null if the
  /// pages are not sharp yet, or if the picture already kept shows the same.
  Future<(ui.Image, _Picture)?> _snap() async {
    if (!mounted || !_ready || _takingPicture || _pictureShown) return null;
    if (_controller.visibleRenderState.value != PdfVisibleRenderState.ready) return null;
    final boundary = _pages.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    final taken = _Picture(_position, boundary.size, dark: Theme.of(context).brightness == Brightness.dark);
    if (taken.shows(_picture)) return null;
    _takingPicture = true;
    try {
      final ratio = MediaQuery.devicePixelRatioOf(context);
      return (await boundary.toImage(pixelRatio: ratio).timeout(const Duration(milliseconds: 300)), taken);
    } on Object {
      return null;
    } finally {
      _takingPicture = false;
    }
  }

  /// Writes a picture to the book's folder. May finish after the reader has
  /// been left.
  Future<void> _keep(ui.Image image, _Picture taken) async {
    final folder = _folder;
    final file = _pictureFile;
    final note = _pictureNote;
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return;
      folder.createSync(recursive: true);
      // The note goes first: a picture without its note is never shown.
      if (note.existsSync()) note.deleteSync();
      await file.writeAsBytes(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
      writeWhole(note, jsonEncode(taken.toJson()));
      _picture = taken;
    } on Object {
      // Without a picture the book opens as it would have anyway.
    } finally {
      image.dispose();
    }
  }

  /// Leaves the book, taking a picture of the screen on the way out so that
  /// it is there the next time. Taking it holds things up by a frame or two;
  /// writing it happens afterwards.
  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    final snapped = await _snap();
    if (mounted) Navigator.of(context).pop();
    if (snapped != null) await _keep(snapped.$1, snapped.$2);
  }

  Future<void> _loadContents(PdfDocument document) async {
    final entries = <TocEntry>[];
    void take(List<PdfOutlineNode> nodes, int depth) {
      for (final node in nodes) {
        final page = node.dest?.pageNumber;
        final title = node.title.trim();
        if (page != null && title.isNotEmpty) entries.add(TocEntry(title, depth, page - 1, 0));
        take(node.children, depth + 1);
      }
    }

    try {
      take(await document.loadOutline(), 0);
    } on Object {
      // A PDF whose table of contents cannot be read is shown without one.
    }
    if (mounted && entries.isNotEmpty) setState(() => _contents = entries);
  }

  /// Brings the line of [position] to the top of the screen at once.
  void _show(Position position) {
    if (!_ready) return;
    final top = topOf(_controller.layout.pageLayouts, position);
    // Already there: moving the pages by nothing would still make the viewer
    // start drawing them over.
    if ((top - _controller.visibleRect.top).abs() < 0.5) return;
    final zoom = _controller.currentZoom;
    final centre = Offset(_controller.visibleRect.center.dx, top + _controller.viewSize.height / zoom / 2);
    _controller.goTo(_controller.calcMatrixFor(centre, zoom: zoom), duration: Duration.zero);
  }

  void _onMoved() {
    if (!_ready || !_controller.isReady) return;
    final pages = _controller.layout.pageLayouts;
    final visible = _controller.visibleRect;
    _position = placeAt(pages, visible.top);
    // The last screen of a book is all of it, wherever its top line is.
    final atEnd = visible.bottom >= _controller.documentSize.height - 1;
    _progress.value = atEnd ? 1 : progressOf(_position, pages.length);
    _place.value = 'Page ${_position.chapter + 1} of ${pages.length}';
    // Once the reader moves on, the picture of where they were is out of date.
    if (_pictureShown && placesDiffer(_position, _saved)) setState(() => _pictureShown = false);
    _pictureDue?.cancel();
    // The place is saved once the pages have come to rest.
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 400), _save);
  }

  void _save() {
    // Opening a book, or a window of another size, moves the page by a hair.
    // That is not reading, and must not count as the latest place.
    if (!placesDiffer(_position, _saved)) return;
    _saved = _position;
    widget.library.saveState(widget.meta.hash, _position, _progress.value);
  }

  // Going places.

  void _goTo(Position target) {
    _backStack.add(_position);
    _show(target);
    _frame.currentState?.offerBack();
  }

  void _goBack() {
    if (_backStack.isNotEmpty) _show(_backStack.removeLast());
  }

  Future<void> _openContents() async {
    _frame.currentState?.hideBar();
    TocEntry? current;
    for (final entry in _contents) {
      if (entry.chapter > _position.chapter) break;
      current = entry;
    }
    final entry = await showContents(context, entries: _contents, current: current);
    if (entry != null && mounted) _goTo(entry.position);
  }

  void _onLink(PdfLink link) {
    _frame.currentState?.tookTap();
    final page = link.dest?.pageNumber;
    if (page != null) _goTo(Position(page - 1));
  }

  /// On a wide window the page has empty room on both sides. The wheel moves
  /// the pages from there too.
  void _onSignalBesideThePage(PointerSignalEvent event) {
    if (!_ready) return;
    final width = context.size?.width ?? 0;
    final beside = (width - PdfReaderScreen.maxPageWidth) / 2;
    final x = event.localPosition.dx;
    if (beside > 0 && (x < beside || x > width - beside)) _controller.handlePointerSignalEvent(event);
  }

  Future<void> _onSelection(PdfTextSelection selection) async {
    _frame.currentState?.selectionChanged(has: selection.hasSelectedText);
    final text = selection.hasSelectedText ? await selection.getSelectedText() : '';
    if (mounted) _translating.select(text);
  }

  // The keyboard.

  bool? _onKey(PdfViewerKeyHandlerParams params, LogicalKeyboardKey key, bool isRealKeyPress) {
    final keyboard = HardwareKeyboard.instance;
    // With Ctrl held the keys are the viewer's own: zooming and copying.
    if (!_ready || keyboard.isControlPressed || keyboard.isAltPressed || keyboard.isMetaPressed) return null;
    final screen = _controller.viewSize.height;
    if (key == LogicalKeyboardKey.space) {
      _glide.scrollBy(keyboard.isShiftPressed ? -0.9 * screen : 0.9 * screen);
    } else if (key == LogicalKeyboardKey.pageDown) {
      _glide.scrollBy(0.9 * screen);
    } else if (key == LogicalKeyboardKey.pageUp) {
      _glide.scrollBy(-0.9 * screen);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      _glide.scrollBy(90);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _glide.scrollBy(-90);
    } else if (key == LogicalKeyboardKey.home) {
      if (isRealKeyPress && placesDiffer(_position, Position.start)) _goTo(Position.start);
    } else if (key == LogicalKeyboardKey.end) {
      if (isRealKeyPress) _goTo(Position(_controller.pageCount - 1, 0, pageParts - 1));
    } else {
      return null;
    }
    return true;
  }

  /// Pixels per PDF point that make [page] sharp at the width it is shown.
  double _sharpness(BuildContext context, PdfPage page, PdfViewerController controller, double estimated) {
    final pixels = controller.viewSize.width * MediaQuery.devicePixelRatioOf(context);
    // A hair over, so rounding never makes the viewer draw the page twice.
    return 1.02 * pixels / page.width;
  }

  /// Turns white paper into the dark page colour and black ink into the
  /// light text colour, and everything between accordingly.
  static ColorFilter _darkPages(LeafColors colors) {
    List<double> row(double paper, double ink, int channel) {
      final scale = (paper - ink) / 255;
      return [for (var i = 0; i < 4; i++) i == channel ? scale : 0, ink];
    }

    final paper = colors.surface;
    final ink = colors.text;
    return ColorFilter.matrix([
      ...row(paper.r * 255, ink.r * 255, 0),
      ...row(paper.g * 255, ink.g * 255, 1),
      ...row(paper.b * 255, ink.b * 255, 2),
      0,
      0,
      0,
      1,
      0,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _leave();
      },
      child: ReaderFrame(
        key: _frame,
        title: widget.meta.title,
        place: _place,
        progress: _progress,
        settings: widget.settings,
        onGoBack: _goBack,
        onContents: _contents.isEmpty ? null : _openContents,
        textSize: false,
        translating: _translating,
        colour: widget.library.colourOf(widget.meta.hash),
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerSignal: _onSignalBesideThePage,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: PdfReaderScreen.maxPageWidth),
              child: _withPicture(
                dark: dark,
                pages: Theme(
                  // The viewer paints what is selected over the page, not under
                  // the letters, so the colour has to let them through.
                  data: Theme.of(context).copyWith(
                    textSelectionTheme: TextSelectionThemeData(
                      selectionColor: colors.accent.withValues(alpha: 0.28),
                      selectionHandleColor: colors.accent,
                    ),
                  ),
                  child: PdfViewer.file(
                    widget.file.path,
                    controller: _controller,
                    params: PdfViewerParams(
                      backgroundColor: colors.surface,
                      layoutStrategy: const SequentialPagesLayout(fitMode: PdfFitMode.fill, margin: 0),
                      pageDropShadow: null,
                      // The same fling as an EPUB, and no sideways give at the edges.
                      scrollPhysics: const ClampingScrollPhysics(),
                      // The mouse wheel and the keys glide as they do in an EPUB, and
                      // a notch of the wheel goes as far.
                      interactionDelegateProvider: _glide,
                      scrollByMouseWheel: GlidingScrollPosition.wheelFactor,
                      onKey: _onKey,
                      keyHandlerParams: const PdfViewerKeyHandlerParams(autofocus: true),
                      getPageRenderingScale: _sharpness,
                      pageImageColorFilter: dark ? _darkPages(colors) : null,
                      calculateInitialPageNumber: (document, controller) => _position.chapter + 1,
                      onViewerReady: _onReady,
                      // Only the links the PDF itself has: a web address spotted
                      // in the text is nothing Feather could open.
                      linkHandlerParams: PdfLinkHandlerParams(onLinkTap: _onLink, enableAutoLinkDetection: false),
                      textSelectionParams: PdfTextSelectionParams(
                        // A switch for measuring what selectable text costs.
                        enabled: !(Diagnostics.instance?.flags.contains('noselect') ?? false),
                        onTextSelectionChange: _onSelection,
                      ),
                      loadingBannerBuilder: (context, bytesDownloaded, totalBytes) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Lays the picture of the last screen over [pages] for as long as it is
  /// wanted and fits: the same place, the same size, the same light or dark.
  Widget _withPicture({required bool dark, required Widget pages}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final picture = _picture;
        final fits = _pictureShown && picture != null && picture.fits(constraints.biggest, dark: dark);
        return Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(key: _pages, child: pages),
            if (fits)
              IgnorePointer(
                child: Image.file(
                  _pictureFile,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.none,
                  gaplessPlayback: true,
                  frameBuilder: (context, child, frame, wasThere) {
                    if (frame != null) Diagnostics.instance?.mark('picture shown');
                    return child;
                  },
                  errorBuilder: (context, error, stack) => const SizedBox.shrink(),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// What a saved picture of the screen shows: the place, the size of the page
/// area and whether it was dark.
class _Picture {
  const _Picture(this.position, this.size, {required this.dark});

  final Position position;
  final Size size;
  final bool dark;

  /// Reads the note kept beside a picture, or returns null if there is none.
  static _Picture? read(File note) {
    try {
      final json = jsonDecode(note.readAsStringSync()) as Map<String, dynamic>;
      return _Picture(
        Position.fromJson(json['position'] as Map<String, dynamic>),
        Size((json['width'] as num).toDouble(), (json['height'] as num).toDouble()),
        dark: json['dark'] as bool,
      );
    } on Object {
      return null;
    }
  }

  bool fits(Size area, {required bool dark}) {
    return dark == this.dark && (area.width - size.width).abs() < 0.5 && (area.height - size.height).abs() < 0.5;
  }

  /// Whether [other] is a picture of the same thing.
  bool shows(_Picture? other) {
    return other != null && !placesDiffer(position, other.position) && other.fits(size, dark: dark);
  }

  Map<String, Object?> toJson() => {
    'position': position.toJson(),
    'width': size.width,
    'height': size.height,
    'dark': dark,
  };
}
