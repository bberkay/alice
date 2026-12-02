import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../app/diagnostics.dart';
import '../book/model.dart';
import '../book/open_book.dart';
import 'block_view.dart';
import 'reader_style.dart';

/// Lets the reader screen ask the list where it is and send it elsewhere.
class BlockListController {
  _BlockListState? _state;

  /// The place at the top of the screen, or null before the list exists.
  Position? get position => _state?._place;

  /// Shows [position] at the top of the screen at once.
  void jumpTo(Position position) => _state?._jumpTo(position);

  /// Glides the text up by this many pixels, or down if negative.
  void scrollBy(double pixels) => _state?._glide(pixels);

  /// Glides the text by this many screens.
  void pageBy(double screens) => _state?._glide(screens * (_state?._screenHeight ?? 0));
}

/// Called with the place now at the top of the screen. [settled] is true once
/// the text has come to rest, [atEnd] when the end of the book is on screen.
typedef MovedHandler = void Function(Position position, {required bool settled, required bool atEnd});

/// A whole book as one scroll.
///
/// Only the blocks near the screen exist as widgets. The list is built around
/// one block, the anchor, which sits at scroll offset zero; earlier blocks
/// grow upwards from it and later ones downwards. That is what lets a book
/// open in the middle, or jump to any chapter, without laying out everything
/// before that point. The list is built anew around the place at the top of
/// the screen whenever the text is laid out afresh: on a jump, a new text
/// size or a new width.
class BlockList extends StatefulWidget {
  const BlockList({
    super.key,
    required this.book,
    required this.initial,
    required this.style,
    required this.controller,
    required this.onLink,
    required this.onMoved,
  });

  final OpenBook book;
  final Position initial;
  final ReaderStyle style;
  final BlockListController controller;
  final LinkHandler onLink;
  final MovedHandler onMoved;

  @override
  State<BlockList> createState() => _BlockListState();
}

class _BlockListState extends State<BlockList> {
  /// The empty space above the first line of the book.
  static const _topSpace = 28.0;

  final _viewportKey = GlobalKey();
  final _views = <int, BlockViewState>{};
  ScrollController _scroll = _GlidingController();
  var _centerKey = UniqueKey();

  /// The place at the top of the screen: where the list was last sent, or
  /// where it was last seen to be after the reader moved it.
  late Position _place;

  /// The block the list is built around.
  late int _anchor;

  /// Whether the line of [_place] still has to be brought to the top.
  var _aligning = false;
  var _generation = 0;
  double? _width;

  var _reportPending = false;
  var _reportSettled = false;
  var _lastReport = Duration.zero;
  final _clock = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
    widget.book.addListener(_onChaptersLoaded);
    _anchorAt(widget.initial);
    Diagnostics.instance?.position = () => _scroll.hasClients ? _scroll.position.pixels : 0;
  }

  @override
  void didUpdateWidget(BlockList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._state = null;
      widget.controller._state = this;
    }
    if (oldWidget.book != widget.book) {
      oldWidget.book.removeListener(_onChaptersLoaded);
      widget.book.addListener(_onChaptersLoaded);
    }
    // Other sizes of text put other words at the top of the screen.
    if (oldWidget.style.size != widget.style.size) _anchorAt(_place);
  }

  @override
  void dispose() {
    if (widget.controller._state == this) widget.controller._state = null;
    widget.book.removeListener(_onChaptersLoaded);
    Diagnostics.instance?.position = null;
    _scroll.dispose();
    super.dispose();
  }

  void _onChaptersLoaded() => setState(() {});

  /// Builds the list anew around [position].
  void _anchorAt(Position position) {
    // The old scroll position is still attached until the next frame is built.
    final previous = _scroll;
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    _scroll = _GlidingController();
    _centerKey = UniqueKey();
    _place = position;
    _anchor = widget.book.globalIndex(position);
    _aligning = true;
    _generation++;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _generation) widget.onMoved(_place, settled: true, atEnd: _atEnd);
    });
  }

  void _jumpTo(Position position) => setState(() => _anchorAt(position));

  double get _screenHeight => _scroll.hasClients ? _scroll.position.viewportDimension : 0;

  void _glide(double pixels) {
    if (!_scroll.hasClients || pixels == 0) return;
    (_scroll.position as _GlidingPosition).glideBy(pixels);
  }

  /// How far the freshly built list has to move so that the line of [_place]
  /// is at the top of the screen. Asked for while the list is being laid out,
  /// just after the anchor block has been, so the first frame is already right.
  /// Only what the blocks were given by their own layout is read here; their
  /// sizes are not this code's to ask for at that moment.
  double _alignment() {
    if (!_aligning) return 0;
    _aligning = false;
    // A book opened at its very beginning shows the space above its first line.
    if (_anchor == 0 && _place.offset <= 0) return -_topSpace;
    if (_place.offset <= 0) return 0;
    final view = _views[_anchor];
    final paragraph = view?.paragraph;
    final box = view?.box;
    if (paragraph == null || box == null) return 0;
    final length = paragraph.text.toPlainText().length;
    if (length == 0) return 0;
    final offset = _place.offset.clamp(0, length - 1);
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: offset, extentOffset: offset + 1),
      boxHeightStyle: BoxHeightStyle.max,
    );
    if (boxes.isEmpty) return 0;
    final lineTop = paragraph.localToGlobal(Offset(0, boxes.first.top), ancestor: box).dy;
    return lineTop > 0.5 ? lineTop : 0;
  }

  bool get _atEnd {
    if (!_scroll.hasClients) return false;
    final position = _scroll.position;
    return position.hasContentDimensions &&
        position.pixels >= position.maxScrollExtent - 1 &&
        _views.containsKey(widget.book.blockCount - 1);
  }

  /// The place at the top of the screen, read from what is laid out.
  Position? _placeOnScreen() {
    final viewport = _viewportKey.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.attached) return null;
    // The block at the top is the first one with something below the top edge.
    BlockViewState? top;
    var topIndex = 1 << 30;
    for (final entry in _views.entries) {
      if (entry.key >= topIndex) continue;
      final content = entry.value.paragraph ?? entry.value.box;
      if (content == null) continue;
      final bottom = content.localToGlobal(Offset(0, content.size.height), ancestor: viewport).dy;
      if (bottom > 1) {
        top = entry.value;
        topIndex = entry.key;
      }
    }
    if (top == null) return null;
    var offset = 0;
    final paragraph = top.paragraph;
    if (paragraph != null) {
      final above = -paragraph.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (above > 0) offset = paragraph.getPositionForOffset(Offset(0, above + 1)).offset;
    }
    return widget.book.positionOf(topIndex, offset);
  }

  /// Reports the place once the frame that shows it has been laid out.
  void _reportSoon({required bool settled}) {
    _reportSettled = _reportSettled || settled;
    if (_reportPending) return;
    _reportPending = true;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final settled = _reportSettled;
      _reportPending = false;
      _reportSettled = false;
      if (!mounted || generation != _generation) return;
      final place = _placeOnScreen();
      if (place == null) return;
      _place = place;
      widget.onMoved(place, settled: settled, atEnd: _atEnd);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollEndNotification) {
      _reportSoon(settled: true);
    } else if (notification is ScrollUpdateNotification) {
      // Often enough for the progress line to follow, cheap enough to ignore.
      if (_clock.elapsed - _lastReport > const Duration(milliseconds: 80)) {
        _lastReport = _clock.elapsed;
        _reportSoon(settled: false);
      }
    }
    return false;
  }

  Widget _item(int index) {
    final book = widget.book;
    return BlockView(
      key: ValueKey(index),
      index: index,
      block: book.blockAt(index),
      book: book,
      style: widget.style,
      startsChapter: index > 0 && book.startsChapter(index),
      onLink: widget.onLink,
      registry: _views,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // A new width breaks the lines elsewhere.
        if (_width != null && (constraints.maxWidth - _width!).abs() > 0.5) _anchorAt(_place);
        _width = constraints.maxWidth;
        // The anchor's chapter has to be in memory before the first frame.
        widget.book.chapter(widget.book.positionOf(_anchor).chapter);
        final count = widget.book.blockCount;
        return NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: KeyedSubtree(
            key: _viewportKey,
            child: CustomScrollView(
              key: ValueKey(_generation),
              controller: _scroll,
              center: _centerKey,
              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
              slivers: [
                const SliverToBoxAdapter(child: SizedBox(height: _topSpace)),
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _item(_anchor - 1 - index),
                    childCount: _anchor,
                    addAutomaticKeepAlives: false,
                  ),
                ),
                _Aligned(
                  key: _centerKey,
                  alignment: _alignment,
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _item(_anchor + index),
                      childCount: count - _anchor,
                      addAutomaticKeepAlives: false,
                    ),
                  ),
                ),
                // Room to bring the last lines up from the bottom edge.
                SliverToBoxAdapter(child: SizedBox(height: constraints.maxHeight * 0.5)),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Lays out the part of the list that starts with the anchor block, then
/// asks [alignment] how far the text still has to move. If it has to, the
/// whole list is laid out again that much further on, within the same frame.
class _Aligned extends SingleChildRenderObjectWidget {
  const _Aligned({super.key, required this.alignment, required Widget sliver}) : super(child: sliver);

  final double Function() alignment;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderAligned(alignment);

  @override
  void updateRenderObject(BuildContext context, _RenderAligned renderObject) => renderObject.alignment = alignment;
}

class _RenderAligned extends RenderProxySliver {
  _RenderAligned(this.alignment);

  double Function() alignment;

  @override
  void performLayout() {
    super.performLayout();
    // Moving the list changes what this is asked to lay out, so the request
    // is never left standing: the next pass comes back here and replaces it.
    final by = alignment();
    if (by != 0) geometry = SliverGeometry(scrollOffsetCorrection: by);
  }
}

/// Makes the mouse wheel and the keyboard glide to where they send the text
/// instead of jumping there. A finger on a screen or a touchpad is not
/// affected: it moves the text itself.
class _GlidingController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) {
    return _GlidingPosition(physics: physics, context: context, oldPosition: oldPosition);
  }
}

class _GlidingPosition extends ScrollPositionWithSingleContext {
  _GlidingPosition({required super.physics, required super.context, super.oldPosition});

  /// One notch of a wheel moves the text about three lines.
  static const _wheelFactor = 2.0;

  double? _target;

  @override
  void pointerScroll(double delta) {
    if (delta == 0) {
      super.pointerScroll(delta);
    } else {
      glideBy(delta * _wheelFactor);
    }
  }

  /// Glides [delta] pixels on from where the text is going already.
  void glideBy(double delta) {
    final from = activity is DrivenScrollActivity ? _target ?? pixels : pixels;
    final target = (from + delta).clamp(minScrollExtent, maxScrollExtent);
    if ((target - pixels).abs() < 0.5) return;
    _target = target;
    animateTo(target, duration: const Duration(milliseconds: 140), curve: Curves.easeOutCubic);
  }
}
