import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import 'translating.dart';
import 'translator.dart';

/// Shows the translation of what is selected, and nothing when nothing is.
///
/// On the phone it is a sheet along the bottom edge, always there and nowhere
/// else: the owner wants it in one place. On a wide window it is a
/// card just under the place where the mouse let go. A tap on it copies the
/// translation.
class TranslationPanel extends StatefulWidget {
  const TranslationPanel({super.key, required this.translating, required this.pointer});

  final Translating translating;

  /// Where the finger or the mouse last touched the page or let go of it.
  final ValueListenable<Offset> pointer;

  @override
  State<TranslationPanel> createState() => _TranslationPanelState();
}

class _TranslationPanelState extends State<TranslationPanel> {
  /// Where the pointer was when the translation now shown arrived. On a wide
  /// window the card goes under that place.
  Offset? _at;
  var _copied = false;
  Timer? _forget;

  @override
  void initState() {
    super.initState();
    widget.translating.addListener(_changed);
  }

  @override
  void didUpdateWidget(TranslationPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.translating != widget.translating) {
      oldWidget.translating.removeListener(_changed);
      widget.translating.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.translating.removeListener(_changed);
    _forget?.cancel();
    super.dispose();
  }

  void _changed() {
    setState(() {
      if (widget.translating.selected == null) {
        _at = null;
      } else if (widget.translating.result != null || widget.translating.failure != null) {
        _at = widget.pointer.value;
      }
      _copied = false;
    });
  }

  Future<void> _copy() async {
    final result = widget.translating.result;
    if (result == null) return;
    await Clipboard.setData(ClipboardData(text: result.text));
    if (!mounted) return;
    setState(() => _copied = true);
    _forget?.cancel();
    _forget = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final translating = widget.translating;
    final at = _at;
    // Nothing is shown before there is something to say: a panel that only
    // says "wait" would cover the page for no reason.
    if (at == null || (translating.result == null && translating.failure == null)) return const SizedBox.shrink();
    final colors = AliceColors.of(context);
    final screen = MediaQuery.sizeOf(context);
    final insets = MediaQuery.paddingOf(context);
    final content = _Content(result: translating.result, failure: translating.failure, copied: _copied);

    if (screen.width < 600) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          color: colors.card,
          elevation: 8,
          shadowColor: const Color(0x55000000),
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _copy,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: screen.height * 0.4, minWidth: double.infinity),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // A rule in the spot colour, as over a note in a book.
                  Container(height: 3, color: colors.accent),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(22, 16, 22, insets.bottom + 18),
                      child: SizedBox(width: double.infinity, child: content),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return CustomSingleChildLayout(
      delegate: _UnderPointer(at),
      child: Material(
        color: colors.card,
        elevation: 6,
        shadowColor: const Color(0x44000000),
        shape: RoundedRectangleBorder(
          borderRadius: cardRadius,
          side: BorderSide(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _copy,
          mouseCursor: SystemMouseCursors.click,
          child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 14), child: content),
        ),
      ),
    );
  }
}

/// Puts the card just under the pointer, as wide as its words need and no
/// wider than reads well. Where there is no room under the pointer it goes
/// above, and it never leaves the window.
class _UnderPointer extends SingleChildLayoutDelegate {
  const _UnderPointer(this.at);

  static const _gap = 22.0;
  static const _edge = 16.0;

  final Offset at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: (constraints.maxWidth - 2 * _edge).clamp(0, 440),
      maxHeight: constraints.maxHeight * 0.45,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final furthestLeft = size.width - childSize.width - _edge;
    final left = furthestLeft < _edge ? _edge : (at.dx - childSize.width / 2).clamp(_edge, furthestLeft);
    final under = at.dy + _gap;
    final fits = under + childSize.height <= size.height - _edge;
    final top = fits ? under : (at.dy - _gap - childSize.height).clamp(_edge, size.height);
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_UnderPointer oldDelegate) => oldDelegate.at != at;
}

class _Content extends StatelessWidget {
  const _Content({required this.result, required this.failure, required this.copied});

  final Translation? result;
  final String? failure;
  final bool copied;

  @override
  Widget build(BuildContext context) {
    final colors = AliceColors.of(context);
    final result = this.result;
    if (result == null) return Text(failure ?? '', style: interface(14, colors.secondary, height: 1.45));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(result.text, style: titleStyle(17, colors.text, weight: 500, height: 1.4)),
        for (final meanings in result.meanings)
          Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // What kind of word it is, on a mark of its own.
                if (meanings.kind.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(right: 9, top: 1),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.14),
                      borderRadius: const BorderRadius.all(Radius.circular(6)),
                    ),
                    child: Text(meanings.kind, style: interface(11.5, colors.accent, weight: 600, height: 1.35)),
                  ),
                Expanded(child: Text(meanings.words.join(', '), style: interface(13.5, colors.text, height: 1.45))),
              ],
            ),
          ),
        if (copied)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Copied', style: interface(12, colors.accent, weight: 500)),
          ),
      ],
    );
  }
}
