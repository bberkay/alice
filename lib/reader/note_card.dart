import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../book/model.dart';
import '../book/open_book.dart';
import 'block_view.dart';
import 'reader_style.dart';

/// The blocks that make up the note at [target]: the block the link points
/// at, and the next one too when the first holds nothing but the note's number.
List<Block> noteBlocks(OpenBook book, Position target) {
  final blocks = book.chapter(target.chapter).blocks;
  if (target.block >= blocks.length) return const [];
  final result = <Block>[blocks[target.block]];
  var length = result.first.length;
  for (var next = target.block + 1; length < 12 && next < blocks.length && result.length < 3; next++) {
    result.add(blocks[next]);
    length += blocks[next].length;
  }
  return result;
}

/// Shows a note over the text, so the reader keeps their place.
Future<void> showNote(
  BuildContext context, {
  required OpenBook book,
  required Position target,
  required ReaderStyle style,
}) {
  final colors = AliceColors.of(context);
  final blocks = noteBlocks(book, target);
  final noteStyle = ReaderStyle(size: (style.size - 1).clamp(14, 22), colors: colors);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.card,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 620),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
      child: SelectionArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 22, bottom: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, block) in blocks.indexed)
                BlockView(
                  index: index,
                  block: block,
                  book: book,
                  style: noteStyle,
                  startsChapter: false,
                  onLink: (_) {},
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
