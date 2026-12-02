import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/diagnostics.dart';
import '../app/settings.dart';
import '../app/theme.dart';
import '../book/model.dart';
import '../book/open_book.dart';
import '../library/library.dart';
import 'block_list.dart';
import 'contents_panel.dart';
import 'note_card.dart';
import 'reader_style.dart';

/// A book, open for reading.
///
/// The screen is the text and a thin line of progress along the bottom edge.
/// A slim bar with the few controls there are comes down on a tap in the
/// middle of the screen, or when the mouse reaches the top edge.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.library,
    required this.settings,
    required this.meta,
    required this.book,
  });

  final Library library;
  final Settings settings;
  final BookMeta meta;
  final OpenBook book;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> with WidgetsBindingObserver {
  final _list = BlockListController();
  final _progress = ValueNotifier<double>(0);
  final _chapterTitle = ValueNotifier<String?>(null);
  final _backStack = <Position>[];
  late Position _position;
  Position? _saved;

  var _barVisible = false;
  var _mouseOnBar = false;
  var _backOffered = false;
  Timer? _hideBar;
  Timer? _hideBack;

  // For telling a tap on the text from a scroll, a selection or a link.
  Offset? _downAt;
  var _downTime = Duration.zero;
  Duration? _linkTime;
  Duration? _selectionTime;
  var _hasSelection = false;
  final _clock = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _position = widget.library.stateOf(widget.meta.hash)?.position ?? Position.start;
    _saved = _position;
    Diagnostics.instance?.readerOpened();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await widget.book.loadRest();
      Diagnostics.instance?.note('chapters read');
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Diagnostics.instance?.readerClosed();
    _save();
    _hideBar?.cancel();
    _hideBack?.cancel();
    _progress.dispose();
    _chapterTitle.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Leaving the app may be the last thing that happens to it.
    if (state != AppLifecycleState.resumed) _save();
  }

  void _onMoved(Position position, {required bool settled, required bool atEnd}) {
    _position = position;
    // The last screen of a book is all of it, wherever its top line is.
    _progress.value = atEnd ? 1 : widget.book.progressAt(position);
    _chapterTitle.value = widget.book.tocEntryAt(position)?.title;
    if (settled) _save();
  }

  void _save() {
    if (_position == _saved) return;
    _saved = _position;
    widget.library.saveState(widget.meta.hash, _position, _progress.value);
  }

  // The bar.

  void _showBar({bool forAWhile = true}) {
    _hideBar?.cancel();
    if (!_barVisible) setState(() => _barVisible = true);
    // Under the mouse it stays for as long as the mouse does.
    if (forAWhile && !_mouseOnBar) _hideBar = Timer(const Duration(seconds: 4), _hideBarNow);
  }

  void _hideBarNow() {
    _hideBar?.cancel();
    if (mounted && _barVisible) setState(() => _barVisible = false);
  }

  /// Hides the bar once the mouse has been away from it for a moment.
  void _hideBarSoon() {
    _hideBar?.cancel();
    _hideBar = Timer(const Duration(milliseconds: 900), _hideBarNow);
  }

  void _onPointerDown(PointerDownEvent event) {
    _downAt = event.kind == PointerDeviceKind.touch ? event.position : null;
    _downTime = _clock.elapsed;
  }

  void _onPointerUp(PointerUpEvent event) {
    final downAt = _downAt;
    _downAt = null;
    if (downAt == null) return;
    final quick = _clock.elapsed - _downTime < const Duration(milliseconds: 250);
    final still = (event.position - downAt).distance < 12;
    final height = MediaQuery.sizeOf(context).height;
    final inMiddle = event.position.dy > height * 0.2 && event.position.dy < height * 0.8;
    if (!quick || !still || !inMiddle) return;
    // Links and the selection hear about the tap after this does.
    Timer(const Duration(milliseconds: 40), () {
      if (!mounted) return;
      if (_hasSelection || _wasJust(_linkTime) || _wasJust(_selectionTime)) return;
      _barVisible ? _hideBarNow() : _showBar();
    });
  }

  bool _wasJust(Duration? time) => time != null && _clock.elapsed - time < const Duration(milliseconds: 300);

  // Going places.

  void _onLink(Span span) {
    _linkTime = _clock.elapsed;
    final target = widget.book.resolveLink(span.link!);
    if (target == null) return;
    if (span.has(SpanStyle.noteRef)) {
      showNote(context, book: widget.book, target: target, style: _style(context));
    } else {
      _goTo(target);
    }
  }

  void _goTo(Position target) {
    _backStack.add(_list.position ?? _position);
    _list.jumpTo(target);
    _hideBack?.cancel();
    setState(() => _backOffered = true);
    _hideBack = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _backOffered = false);
    });
  }

  // The keyboard.

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isAltPressed || keyboard.isMetaPressed) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final settings = widget.settings;
    if (keyboard.isControlPressed) {
      if (key == LogicalKeyboardKey.equal || key == LogicalKeyboardKey.add || key == LogicalKeyboardKey.numpadAdd) {
        settings.stepTextSize(1);
      } else if (key == LogicalKeyboardKey.minus || key == LogicalKeyboardKey.numpadSubtract) {
        settings.stepTextSize(-1);
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    final lines = _style(context).size * 1.65 * 3;
    if (key == LogicalKeyboardKey.space) {
      _list.pageBy(keyboard.isShiftPressed ? -0.9 : 0.9);
      return KeyEventResult.handled;
    }
    // With Shift held, the arrows stretch the selection instead.
    if (keyboard.isShiftPressed) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown) {
      _list.scrollBy(lines);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _list.scrollBy(-lines);
    } else if (key == LogicalKeyboardKey.pageDown) {
      _list.pageBy(0.9);
    } else if (key == LogicalKeyboardKey.pageUp) {
      _list.pageBy(-0.9);
    } else if (key == LogicalKeyboardKey.home && event is KeyDownEvent) {
      if (_position != Position.start) _goTo(Position.start);
    } else if (key == LogicalKeyboardKey.end && event is KeyDownEvent) {
      _goTo(widget.book.positionOf(widget.book.blockCount - 1));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _goBack() {
    if (_backStack.isEmpty) return;
    _list.jumpTo(_backStack.removeLast());
    _hideBack?.cancel();
    setState(() => _backOffered = false);
  }

  Future<void> _openContents() async {
    _hideBarNow();
    final entry = await showContents(
      context,
      entries: widget.book.index.toc,
      current: widget.book.tocEntryAt(_position),
    );
    if (entry != null && mounted) _goTo(entry.position);
  }

  void _toggleTheme() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    widget.settings.theme = dark ? ThemeChoice.light : ThemeChoice.dark;
  }

  ReaderStyle _style(BuildContext context) =>
      ReaderStyle(size: widget.settings.textSize, colors: LeafColors.of(context));

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    final settings = widget.settings;
    return SystemBars(
      color: colors.surface,
      child: Scaffold(
        backgroundColor: colors.surface,
        body: Stack(
          children: [
            Positioned.fill(
              child: SafeArea(
                bottom: false,
                child: Listener(
                  onPointerDown: _onPointerDown,
                  onPointerUp: _onPointerUp,
                  child: Focus(
                    autofocus: true,
                    onKeyEvent: _onKey,
                    child: SelectionArea(
                      onSelectionChanged: (selection) {
                        final has = selection != null && selection.plainText.isNotEmpty;
                        // The tap that clears a selection is not a tap for the bar.
                        if (_hasSelection && !has) _selectionTime = _clock.elapsed;
                        _hasSelection = has;
                      },
                      child: BlockList(
                        book: widget.book,
                        initial: _position,
                        style: _style(context),
                        controller: _list,
                        onLink: _onLink,
                        onMoved: _onMoved,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(left: 0, right: 0, bottom: 0, child: _ProgressLine(progress: _progress)),
            // Reaching the top edge with the mouse brings the bar down.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 14,
              child: MouseRegion(
                opaque: false,
                onEnter: (_) => _showBar(forAWhile: false),
                onExit: (_) => _hideBarSoon(),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: IgnorePointer(
                ignoring: !_barVisible,
                child: AnimatedSlide(
                  offset: _barVisible ? Offset.zero : const Offset(0, -1),
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  child: MouseRegion(
                    onEnter: (_) {
                      _mouseOnBar = true;
                      _hideBar?.cancel();
                    },
                    onExit: (_) {
                      _mouseOnBar = false;
                      _hideBarSoon();
                    },
                    child: _TopBar(
                      title: widget.meta.title,
                      chapter: _chapterTitle,
                      progress: _progress,
                      hasContents: widget.book.index.toc.isNotEmpty,
                      onBack: () => Navigator.of(context).maybePop(),
                      onContents: _openContents,
                      onSmaller: settings.canShrink ? () => settings.stepTextSize(-1) : null,
                      onLarger: settings.canGrow ? () => settings.stepTextSize(1) : null,
                      onTheme: _toggleTheme,
                      onUsed: _showBar,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 28,
              child: IgnorePointer(
                ignoring: !_backOffered,
                child: AnimatedOpacity(
                  opacity: _backOffered ? 1 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: Center(child: _BackPill(onPressed: _goBack)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The thin line along the bottom edge that shows how far into the book the
/// reader is.
class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.progress});

  final ValueListenable<double> progress;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    return RepaintBoundary(
      child: ValueListenableBuilder(
        valueListenable: progress,
        builder: (context, value, child) => Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: value.clamp(0.0, 1.0),
            child: Container(height: 2, color: colors.accent),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.chapter,
    required this.progress,
    required this.hasContents,
    required this.onBack,
    required this.onContents,
    required this.onSmaller,
    required this.onLarger,
    required this.onTheme,
    required this.onUsed,
  });

  final String title;
  final ValueListenable<String?> chapter;
  final ValueListenable<double> progress;
  final bool hasContents;
  final VoidCallback onBack;
  final VoidCallback onContents;
  final VoidCallback? onSmaller;
  final VoidCallback? onLarger;
  final VoidCallback onTheme;

  /// Called when a control that leaves the bar open was used, to keep it open.
  final VoidCallback onUsed;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    VoidCallback? keepingOpen(VoidCallback? action) => action == null
        ? null
        : () {
            action();
            onUsed();
          };
    return Material(
      color: colors.card,
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.border)),
        ),
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                const SizedBox(width: 4),
                _BarButton(icon: Icons.arrow_back, tooltip: 'Library', onPressed: onBack),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: ListenableBuilder(
                      listenable: Listenable.merge([chapter, progress]),
                      builder: (context, child) {
                        final percent = '${(progress.value * 100).floor()}%';
                        final name = chapter.value;
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: interface(14, colors.text, weight: 600),
                            ),
                            Text(
                              name == null || name == title ? percent : '$percent · $name',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: interface(12, colors.secondary),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                if (hasContents) _BarButton(icon: Icons.toc, tooltip: 'Contents', onPressed: onContents),
                _BarButton(icon: Icons.text_decrease, tooltip: 'Smaller text', onPressed: keepingOpen(onSmaller)),
                _BarButton(icon: Icons.text_increase, tooltip: 'Larger text', onPressed: keepingOpen(onLarger)),
                _BarButton(
                  icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                  tooltip: dark ? 'Light' : 'Dark',
                  onPressed: keepingOpen(onTheme),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    return IconButton(
      icon: Icon(icon, size: 22),
      tooltip: tooltip,
      onPressed: onPressed,
      color: colors.text,
      disabledColor: colors.border,
      padding: EdgeInsets.zero,
      // Wide enough for a thumb, narrow enough to leave the title some room.
      constraints: const BoxConstraints.tightFor(width: 42, height: 44),
      style: IconButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: controlRadius)),
    );
  }
}

/// Offered for a few seconds after a jump, to return to where the reader was.
class _BackPill extends StatelessWidget {
  const _BackPill({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    return Material(
      color: colors.card,
      shape: StadiumBorder(side: BorderSide(color: colors.border)),
      elevation: 2,
      shadowColor: const Color(0x33000000),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.undo, size: 18, color: colors.text),
              const SizedBox(width: 8),
              Text('Back to where you were', style: interface(14, colors.text, weight: 500)),
            ],
          ),
        ),
      ),
    );
  }
}
