import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../app/diagnostics.dart';
import '../book/model.dart';
import '../book/open_book.dart';
import 'reader_style.dart';

/// Called when a link is tapped, with the span that carries it.
typedef LinkHandler = void Function(Span span);

/// One block of a book on screen.
///
/// While it is on screen it is listed in [registry] under its [index], so the
/// list can ask where it is and which character is at a given height.
class BlockView extends StatefulWidget {
  const BlockView({
    super.key,
    required this.index,
    required this.block,
    required this.book,
    required this.style,
    required this.startsChapter,
    required this.onLink,
    this.registry,
  });

  /// The block's number counted from the start of the book.
  final int index;

  /// Null if the book has no block of this number.
  final Block? block;
  final OpenBook book;
  final ReaderStyle style;

  /// Whether this is the first block of a chapter after the first.
  final bool startsChapter;
  final LinkHandler onLink;
  final Map<int, BlockViewState>? registry;

  @override
  State<BlockView> createState() => BlockViewState();
}

class BlockViewState extends State<BlockView> {
  final _textKey = GlobalKey();
  final _recognizers = <TapGestureRecognizer>[];
  TextSpan? _span;

  RenderBox? get box {
    final object = context.findRenderObject();
    return object is RenderBox && object.attached && object.hasSize ? object : null;
  }

  /// The laid-out text, if this block is text.
  RenderParagraph? get paragraph {
    // Where text can be selected, the text is wrapped in a thing or two.
    var object = _textKey.currentContext?.findRenderObject();
    while (object != null && object is! RenderParagraph) {
      RenderObject? first;
      object.visitChildren((child) => first ??= child);
      object = first;
    }
    return object is RenderParagraph && object.attached && object.hasSize ? object : null;
  }

  @override
  void initState() {
    super.initState();
    widget.registry?[widget.index] = this;
  }

  @override
  void didUpdateWidget(BlockView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      if (oldWidget.registry?[oldWidget.index] == this) oldWidget.registry?.remove(oldWidget.index);
      widget.registry?[widget.index] = this;
    }
    if (!identical(oldWidget.block, widget.block) || oldWidget.style != widget.style) _forgetSpan();
  }

  @override
  void dispose() {
    if (widget.registry?[widget.index] == this) widget.registry?.remove(widget.index);
    _forgetSpan();
    super.dispose();
  }

  void _forgetSpan() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
    _span = null;
  }

  TextSpan _buildSpan(TextBlock block, TextStyle base) {
    Diagnostics.instance?.builtText(block.length);
    final style = widget.style;
    return TextSpan(
      children: [
        for (final span in block.spans)
          TextSpan(
            text: style.textOf(span),
            style: style.forSpan(span, base),
            recognizer: span.link == null ? null : _recognizerFor(span),
            mouseCursor: span.link == null ? null : SystemMouseCursors.click,
          ),
      ],
    );
  }

  TapGestureRecognizer _recognizerFor(Span span) {
    final recognizer = TapGestureRecognizer()..onTap = () => widget.onLink(span);
    _recognizers.add(recognizer);
    return recognizer;
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final block = widget.block;
    final chapterGap = widget.startsChapter ? style.size * 3 : 0.0;
    final Widget content = switch (block) {
      null => const SizedBox.shrink(),
      TextBlock() => _text(block, chapterGap),
      ImageBlock() => Padding(
        padding: EdgeInsets.only(top: chapterGap + style.size * 0.4, bottom: style.size * 1.2),
        child: _Picture(block: block, book: widget.book),
      ),
      RuleBlock() => Padding(
        padding: EdgeInsets.only(top: chapterGap + style.size * 0.6, bottom: style.size * 1.4),
        child: Center(child: Container(width: 96, height: 1, color: style.colors.border)),
      ),
    };
    final margin = MediaQuery.sizeOf(context).width < 600 ? 22.0 : 32.0;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: ReaderStyle.maxColumnWidth),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: SizedBox(width: double.infinity, child: content),
        ),
      ),
    );
  }

  Widget _text(TextBlock block, double chapterGap) {
    final style = widget.style;
    final base = style.forBlock(block);
    final span = _span ??= _buildSpan(block, base);
    Widget text = Text.rich(
      span,
      key: _textKey,
      style: base,
      textAlign: switch (block.alignment) {
        TextAlignment.start => TextAlign.start,
        TextAlignment.center => TextAlign.center,
        TextAlignment.end => TextAlign.end,
      },
    );
    if (block.kind == TextKind.listItem) {
      text = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: style.markerWidth,
            // The bullet is not part of the book's text, so it is not selectable.
            child: block.marker == null ? null : SelectionContainer.disabled(child: Text(block.marker!, style: base)),
          ),
          Expanded(child: text),
        ],
      );
    }
    final (double above, double below) = switch (block.kind) {
      TextKind.heading => (widget.startsChapter ? 0.0 : style.size * 1.1, style.size * 0.7),
      TextKind.listItem => (0.0, style.size * 0.4),
      TextKind.tableRow => (0.0, style.size * 0.3),
      TextKind.paragraph || TextKind.preformatted => (0.0, style.paragraphGap),
    };
    return Padding(
      padding: EdgeInsets.only(left: block.indent * style.indentStep, top: chapterGap + above, bottom: below),
      child: text,
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({required this.block, required this.book});

  final ImageBlock block;
  final OpenBook book;

  Widget _notePicture(BuildContext context, Widget child, int? frame, bool wasThere) {
    if (frame != null) Diagnostics.instance?.note('picture ${block.width}x${block.height}');
    return child;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // As large as the picture is, but never wider than the column or
        // taller than most of the screen.
        final tallest = MediaQuery.sizeOf(context).height * 0.85;
        final scale = [1.0, constraints.maxWidth / block.width, tallest / block.height].reduce(math.min);
        final width = block.width * scale;
        final height = block.height * scale;
        return Center(
          child: Image.file(
            book.imageFile(block.file),
            width: width,
            height: height,
            fit: BoxFit.contain,
            // Decoded at the size it is shown, not at the size of the file.
            cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
            semanticLabel: block.alt,
            frameBuilder: Diagnostics.instance == null ? null : _notePicture,
            errorBuilder: (context, error, stack) => SizedBox(width: width, height: height),
          ),
        );
      },
    );
  }
}
