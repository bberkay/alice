import 'dart:io';
import 'dart:isolate';

import 'book_files.dart';
import 'model.dart';

/// A parsed book that is being read.
///
/// The index is in memory from the start. A chapter is read from disk when
/// something in it is first asked for, which takes a few thousandths of a
/// second, and [loadRest] brings in all the others in the background so that
/// reading on never has to wait for one.
class OpenBook {
  OpenBook._(this.folder, this.index) : _chapters = List.filled(index.chapters.length, null) {
    var blocks = 0;
    var length = 0;
    for (final chapter in index.chapters) {
      _firstBlock.add(blocks);
      _lengthBefore.add(length);
      blocks += chapter.blocks;
      length += chapter.length;
    }
    _firstBlock.add(blocks);
    _lengthBefore.add(length);
  }

  /// Opens the parsed book in [folder], or returns null if it has to be
  /// parsed again first.
  static OpenBook? open(Directory folder) {
    final index = readBookIndex(folder);
    return index == null ? null : OpenBook._(folder, index);
  }

  final Directory folder;
  final BookIndex index;
  final List<Chapter?> _chapters;

  /// The number of blocks, and of characters, before each chapter. Both have
  /// one more entry than there are chapters: the totals.
  final List<int> _firstBlock = [];
  final List<int> _lengthBefore = [];
  final Map<int, List<int>> _lengthBeforeBlock = {};
  bool _loadingRest = false;

  int get blockCount => index.blockCount;

  /// The chapter, read from disk now if it is not in memory yet.
  Chapter chapter(int number) => _chapters[number] ??= readChapter(folder, number);

  Chapter? chapterIfLoaded(int number) => _chapters[number];

  /// Reads every chapter not yet in memory, without holding up the screen.
  Future<void> loadRest() async {
    if (_loadingRest) return;
    _loadingRest = true;
    final missing = [
      for (var number = 0; number < _chapters.length; number++)
        if (_chapters[number] == null) number,
    ];
    if (missing.isEmpty) return;
    final path = folder.path;
    final loaded = await Isolate.run(() => [for (final number in missing) readChapter(Directory(path), number)]);
    for (var i = 0; i < missing.length; i++) {
      _chapters[missing[i]] ??= loaded[i];
    }
  }

  /// The block's number counted from the start of the book.
  int globalIndex(Position position) {
    final chapter = position.chapter.clamp(0, index.chapters.length - 1);
    final last = _firstBlock[chapter + 1] - 1;
    return (_firstBlock[chapter] + position.block).clamp(0, last < 0 ? 0 : last).clamp(0, blockCount - 1);
  }

  /// The place of the block with the given number counted from the start.
  Position positionOf(int global, [int offset = 0]) {
    // The last chapter that starts at or before the block.
    var low = 0;
    var high = index.chapters.length - 1;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      if (_firstBlock[middle] <= global) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    // Chapters without blocks share a start with the one after them.
    while (low < index.chapters.length - 1 && index.chapters[low].blocks == 0) {
      low++;
    }
    return Position(low, global - _firstBlock[low], offset);
  }

  /// The block with the given number, or null if the book has no such block.
  Block? blockAt(int global) {
    if (global < 0 || global >= blockCount) return null;
    final position = positionOf(global);
    final blocks = chapter(position.chapter).blocks;
    return position.block >= blocks.length ? null : blocks[position.block];
  }

  /// Whether the block is the first of its chapter.
  bool startsChapter(int global) => positionOf(global).block == 0;

  /// How far through the book [position] is, from 0 to 1.
  double progressAt(Position position) {
    final total = index.length;
    if (total == 0) return 0;
    final number = position.chapter.clamp(0, index.chapters.length - 1);
    final size = index.chapters[number];
    final loaded = _chapters[number];
    int within;
    if (loaded != null) {
      final before = _lengthBeforeBlock[number] ??= _runningLengths(loaded);
      within = before[position.block.clamp(0, loaded.blocks.length)] + position.offset;
    } else {
      // Close enough until the chapter is in memory.
      within = size.blocks == 0 ? 0 : size.length * position.block ~/ size.blocks;
    }
    return ((_lengthBefore[number] + within.clamp(0, size.length)) / total).clamp(0.0, 1.0);
  }

  static List<int> _runningLengths(Chapter chapter) {
    final lengths = <int>[0];
    for (final block in chapter.blocks) {
      lengths.add(lengths.last + block.length);
    }
    return lengths;
  }

  /// Where a link inside the book leads: "12" or "12#note4". Null if the
  /// link does not belong to this book.
  Position? resolveLink(String link) {
    final hash = link.indexOf('#');
    final number = int.tryParse(hash < 0 ? link : link.substring(0, hash));
    if (number == null || number < 0 || number >= index.chapters.length) return null;
    if (hash < 0) return Position(number);
    final anchor = chapter(number).anchors[link.substring(hash + 1)];
    return anchor == null ? Position(number) : Position(number, anchor.block, anchor.offset);
  }

  /// The entry of the table of contents that [position] falls under.
  TocEntry? tocEntryAt(Position position) {
    TocEntry? found;
    for (final entry in index.toc) {
      if (entry.position.compareTo(Position(position.chapter, position.block)) > 0) break;
      found = entry;
    }
    return found;
  }

  File imageFile(String file) => File('${folder.path}/$file');
}
