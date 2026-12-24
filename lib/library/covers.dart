import 'dart:io';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

import '../app/paths.dart';
import '../book/book_files.dart';
import 'library.dart';

/// How wide a cover is kept, in pixels: enough for a sharp cover in the grid
/// on either device.
const coverWidth = 360;

/// Makes the small picture of a book's cover that the library shows: the
/// cover an EPUB names, or the first page of a PDF. Returns whether there is
/// a new picture; a book without a cover, or one that cannot be drawn, is
/// shown by its title instead.
Future<bool> makeCover(AppPaths paths, BookMeta meta) async {
  final target = paths.coverFile(meta.hash);
  if (target.existsSync()) return false;
  try {
    final image = meta.format == 'pdf'
        ? await _firstPage(paths.bookFile(meta.hash, 'pdf'))
        : await _epubCover(paths.parsedFolder(meta.hash));
    if (image == null) return false;
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return false;
    final fresh = File('${target.path}.new');
    await fresh.writeAsBytes(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
    insist(() => fresh.renameSync(target.path));
    return true;
  } on Object {
    return false;
  }
}

Future<ui.Image?> _epubCover(Directory parsed) async {
  final cover = readBookIndex(parsed)?.cover;
  if (cover == null) return null;
  final file = File('${parsed.path}/$cover');
  if (!file.existsSync()) return null;
  final buffer = await ui.ImmutableBuffer.fromUint8List(await file.readAsBytes());
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  // Made smaller if it is larger than needed, never larger.
  final width = descriptor.width > coverWidth ? coverWidth : descriptor.width;
  final codec = await descriptor.instantiateCodec(targetWidth: width);
  final frame = await codec.getNextFrame();
  codec.dispose();
  descriptor.dispose();
  buffer.dispose();
  return frame.image;
}

Future<ui.Image?> _firstPage(File file) async {
  pdfrxFlutterInitialize();
  final document = await PdfDocument.openFile(file.path);
  try {
    if (document.pages.isEmpty) return null;
    final page = document.pages.first;
    final height = coverWidth * page.height / page.width;
    final drawn = await page.render(fullWidth: coverWidth.toDouble(), fullHeight: height, backgroundColor: 0xFFFFFFFF);
    if (drawn == null) return null;
    try {
      return await drawn.createImage();
    } finally {
      drawn.dispose();
    }
  } finally {
    await document.dispose();
  }
}
