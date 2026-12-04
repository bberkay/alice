import 'dart:typed_data';

/// The kind and pixel size of an image, read from the first bytes of its file.
typedef ImageInfo = ({String extension, int width, int height});

/// Reads the size of a PNG, JPEG, GIF or WebP image without decoding it.
///
/// Returns null for anything else, including SVG, which Feather does not draw.
ImageInfo? readImageInfo(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  if (bytes.length >= 24 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) {
    return (extension: 'png', width: data.getUint32(16), height: data.getUint32(20));
  }
  if (bytes.length >= 10 && bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
    return (extension: 'gif', width: data.getUint16(6, Endian.little), height: data.getUint16(8, Endian.little));
  }
  if (bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) return _jpeg(bytes, data);
  if (bytes.length >= 30 && _ascii(bytes, 0) == 'RIFF' && _ascii(bytes, 8) == 'WEBP') return _webp(bytes, data);
  return null;
}

String _ascii(Uint8List bytes, int start) => String.fromCharCodes(bytes, start, start + 4);

ImageInfo? _jpeg(Uint8List bytes, ByteData data) {
  var position = 2;
  while (position + 9 < bytes.length) {
    if (bytes[position] != 0xFF) {
      position++;
      continue;
    }
    final marker = bytes[position + 1];
    // Padding, and markers that stand alone.
    if (marker == 0xFF) {
      position++;
      continue;
    }
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD9)) {
      position += 2;
      continue;
    }
    final length = data.getUint16(position + 2);
    // The frame headers, which carry the size. C4, C8 and CC are other tables.
    final isFrame = marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC;
    if (isFrame) {
      return (extension: 'jpg', width: data.getUint16(position + 7), height: data.getUint16(position + 5));
    }
    position += 2 + length;
  }
  return null;
}

ImageInfo? _webp(Uint8List bytes, ByteData data) {
  switch (_ascii(bytes, 12)) {
    case 'VP8 ':
      return (
        extension: 'webp',
        width: data.getUint16(26, Endian.little) & 0x3FFF,
        height: data.getUint16(28, Endian.little) & 0x3FFF,
      );
    case 'VP8L':
      final bits = data.getUint32(21, Endian.little);
      return (extension: 'webp', width: (bits & 0x3FFF) + 1, height: ((bits >> 14) & 0x3FFF) + 1);
    case 'VP8X':
      int size(int at) => (bytes[at] | bytes[at + 1] << 8 | bytes[at + 2] << 16) + 1;
      return (extension: 'webp', width: size(24), height: size(27));
  }
  return null;
}
