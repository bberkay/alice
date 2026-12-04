import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// The first bytes of a PNG that claims the given size. Enough for code that
/// only reads an image's header.
Uint8List fakePng(int width, int height) {
  final data = ByteData(33);
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  for (var i = 0; i < signature.length; i++) {
    data.setUint8(i, signature[i]);
  }
  data.setUint32(8, 13);
  for (var i = 0; i < 4; i++) {
    data.setUint8(12 + i, 'IHDR'.codeUnitAt(i));
  }
  data.setUint32(16, width);
  data.setUint32(20, height);
  return data.buffer.asUint8List();
}

String xhtml(String body, {String head = ''}) =>
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">'
    '<head><title>t</title>$head</head><body>$body</body></html>';

/// Builds a small EPUB in memory.
///
/// [chapters] maps file names inside OEBPS to their XHTML, in reading order.
/// [extra] adds other files to OEBPS and to the manifest.
Uint8List buildEpub({
  required Map<String, String> chapters,
  String title = 'A Test Book',
  String? author = 'Some Writer',
  String? ncx,
  String? nav,
  String? css,
  String metadata = '',
  Map<String, List<int>> extra = const {},
  Map<String, List<int>> outside = const {},
}) {
  final archive = Archive();
  void add(String name, List<int> bytes) => archive.addFile(ArchiveFile.bytes(name, bytes));

  add('mimetype', utf8.encode('application/epub+zip'));
  add(
    'META-INF/container.xml',
    utf8.encode(
      '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
      '<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>'
      '</container>',
    ),
  );

  String mediaType(String name) {
    if (name.endsWith('.png')) return 'image/png';
    if (name.endsWith('.jpg')) return 'image/jpeg';
    if (name.endsWith('.svg')) return 'image/svg+xml';
    return 'application/octet-stream';
  }

  final manifest = StringBuffer();
  final spine = StringBuffer();
  var number = 0;
  for (final name in chapters.keys) {
    manifest.write('<item id="c$number" href="$name" media-type="application/xhtml+xml"/>');
    spine.write('<itemref idref="c$number"/>');
    number++;
  }
  for (final name in extra.keys) {
    manifest.write('<item id="x${number++}" href="$name" media-type="${mediaType(name)}"/>');
  }
  if (ncx != null) manifest.write('<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>');
  if (nav != null) {
    manifest.write('<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>');
  }
  if (css != null) manifest.write('<item id="css" href="style.css" media-type="text/css"/>');

  add(
    'OEBPS/content.opf',
    utf8.encode(
      '<?xml version="1.0" encoding="utf-8"?>'
      '<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="id">'
      '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
      '<dc:title>$title</dc:title>${author == null ? '' : '<dc:creator>$author</dc:creator>'}'
      '<dc:language>en</dc:language>$metadata</metadata>'
      '<manifest>$manifest</manifest><spine toc="ncx">$spine</spine></package>',
    ),
  );
  chapters.forEach((name, text) => add('OEBPS/$name', utf8.encode(text)));
  extra.forEach((name, bytes) => add('OEBPS/$name', bytes));
  outside.forEach(add);
  if (ncx != null) add('OEBPS/toc.ncx', utf8.encode(ncx));
  if (nav != null) add('OEBPS/nav.xhtml', utf8.encode(nav));
  if (css != null) add('OEBPS/style.css', utf8.encode(css));
  // With one time written in it whenever it is made: the same book made
  // twice is then the same bytes, and so the same book to the library.
  return ZipEncoder().encodeBytes(archive, modified: DateTime(2026));
}
