import 'dart:async';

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
import 'reader_frame.dart';
import 'reader_style.dart';
import '../translate/translating.dart';
import '../translate/translation_cache.dart';
import '../translate/translator.dart';

/// An EPUB, open for reading: its text as one scroll, inside a [ReaderFrame].
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.library,
    required this.settings,
    required this.translator,
    required this.meta,
    required this.book,
  });

  final Library library;
  final Settings settings;
  final Translator translator;
  final BookMeta meta;
  final OpenBook book;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> with WidgetsBindingObserver {
  final _frame = GlobalKey<ReaderFrameState>();
  final _list = BlockListController();
  final _progress = ValueNotifier<double>(0);
  final _chapterTitle = ValueNotifier<String?>(null);
  final _backStack = <Position>[];
  late final _translating = Translating(
    widget.translator,
    TranslationCache(widget.library.paths.translationFile(widget.meta.hash)),
  );
  late Position _position;
  Position? _saved;
  late final StreamSubscription<String> _arrivals;
  var _following = false;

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
    Diagnostics.instance?.readerOpened();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (was != null && state != null && was.position != state.position && mounted) {
        _backStack.add(was.position);
        _frame.currentState?.offerBack(from: state.device);
      }
      await widget.book.loadRest();
      Diagnostics.instance?.note('chapters read');
    });
  }

  /// Goes to the place that has just come from the other device, where the
  /// book was read on while it lay open here, and offers the way back.
  void _follow() {
    final library = widget.library;
    final state = library.stateOf(widget.meta.hash);
    library.takePrevious(widget.meta.hash);
    final here = _list.position ?? _position;
    if (state == null || state.position == here) return;
    Diagnostics.log('FOLLOWED|${state.device}');
    _backStack.add(here);
    // Arriving there is not reading: it must not count as this device's place.
    _following = true;
    _saved = state.position;
    _list.jumpTo(state.position);
    _frame.currentState?.offerBack(from: state.device);
  }

  @override
  void dispose() {
    _arrivals.cancel();
    WidgetsBinding.instance.removeObserver(this);
    Diagnostics.instance?.readerClosed();
    _save();
    _translating.dispose();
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
    if (settled && _following) {
      _following = false;
      _saved = position;
    }
    if (settled) _save();
  }

  void _save() {
    if (_position == _saved) return;
    _saved = _position;
    widget.library.saveState(widget.meta.hash, _position, _progress.value);
  }

  // Going places.

  void _onLink(Span span) {
    _frame.currentState?.tookTap();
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
    _frame.currentState?.offerBack();
  }

  void _goBack() {
    if (_backStack.isNotEmpty) _list.jumpTo(_backStack.removeLast());
  }

  Future<void> _openContents() async {
    _frame.currentState?.hideBar();
    final entry = await showContents(
      context,
      entries: widget.book.index.toc,
      current: widget.book.tocEntryAt(_position),
    );
    if (entry != null && mounted) _goTo(entry.position);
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

  ReaderStyle _style(BuildContext context) =>
      ReaderStyle(size: widget.settings.textSize, colors: AliceColors.of(context));

  @override
  Widget build(BuildContext context) {
    return ReaderFrame(
      key: _frame,
      title: widget.meta.title,
      place: _chapterTitle,
      progress: _progress,
      settings: widget.settings,
      onGoBack: _goBack,
      onContents: widget.book.index.toc.isEmpty ? null : _openContents,
      translating: _translating,
      colour: widget.library.colourOf(widget.meta.hash),
      child: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: SelectionArea(
          onSelectionChanged: (selection) {
            final text = selection?.plainText ?? '';
            _frame.currentState?.selectionChanged(has: text.isNotEmpty);
            _translating.select(text);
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
    );
  }
}
