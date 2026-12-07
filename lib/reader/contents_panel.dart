import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../book/model.dart';

const _rowHeight = 44.0;

/// Shows the table of contents and returns the entry that was chosen.
///
/// On a phone it comes up from the bottom, no taller than it needs to be; on
/// a wide window it slides in from the left.
Future<TocEntry?> showContents(BuildContext context, {required List<TocEntry> entries, TocEntry? current}) {
  final screen = MediaQuery.sizeOf(context);
  final colors = AliceColors.of(context);
  if (screen.width < 700) {
    final needed = (entries.length * _rowHeight + 72) / screen.height;
    return showModalBottomSheet<TocEntry>(
      context: context,
      backgroundColor: colors.card,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: needed.clamp(0.25, 0.7),
        minChildSize: 0.2,
        maxChildSize: math.max(0.7, math.min(needed, 0.92)),
        builder: (context, scroll) => _ContentsList(entries: entries, current: current, controller: scroll),
      ),
    );
  }
  return showGeneralDialog<TocEntry>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close contents',
    barrierColor: const Color(0x33000000),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (context, animation, secondary) => Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: colors.card,
        child: SafeArea(
          child: SizedBox(
            width: 360,
            height: double.infinity,
            child: _ContentsList(entries: entries, current: current),
          ),
        ),
      ),
    ),
    transitionBuilder: (context, animation, secondary, child) => SlideTransition(
      position: Tween(
        begin: const Offset(-1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
      child: child,
    ),
  );
}

class _ContentsList extends StatefulWidget {
  const _ContentsList({required this.entries, this.current, this.controller});

  final List<TocEntry> entries;
  final TocEntry? current;
  final ScrollController? controller;

  @override
  State<_ContentsList> createState() => _ContentsListState();
}

class _ContentsListState extends State<_ContentsList> {
  ScrollController? _own;

  ScrollController get _controller => widget.controller ?? (_own ??= ScrollController());

  @override
  void initState() {
    super.initState();
    // A long list opens with the chapter being read in view, a few rows down.
    final index = widget.current == null ? -1 : widget.entries.indexOf(widget.current!);
    if (index > 4) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller.hasClients) return;
        final position = _controller.position;
        position.jumpTo(((index - 3) * _rowHeight).clamp(position.minScrollExtent, position.maxScrollExtent));
      });
    }
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AliceColors.of(context);
    final entries = widget.entries;
    return ListView.builder(
      controller: _controller,
      padding: const EdgeInsets.symmetric(vertical: 12),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final isCurrent = identical(entry, widget.current);
        return InkWell(
          onTap: () => Navigator.of(context).pop(entry),
          // The chapter being read stands on a ground of its own.
          child: Container(
            color: isCurrent ? colors.selection.withValues(alpha: 0.6) : null,
            constraints: const BoxConstraints(minHeight: _rowHeight),
            child: Padding(
              padding: EdgeInsets.fromLTRB(20 + entry.depth.clamp(0, 4) * 16, 10, 20, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  entry.title,
                  style: interface(
                    entry.depth == 0 ? 15 : 14,
                    isCurrent ? colors.accent : (entry.depth == 0 ? colors.text : colors.secondary),
                    weight: isCurrent ? 600 : 400,
                    height: 1.35,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
