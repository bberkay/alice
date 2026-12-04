import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// The colour a cover has most of, for tinting what stands for the book
/// elsewhere: the card it lies on in the library, the bar over its pages.
///
/// It is read off a copy of the picture a few pixels wide, which the engine
/// makes away from the screen. The picture's colours are sorted by hue, and
/// the hue there is most of wins, vivid parts counting for more than pale or
/// dark ones. Zero if the cover has no colour to speak of or cannot be read.
Future<int> colourOfCover(File picture) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(await picture.readAsBytes());
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final codec = await descriptor.instantiateCodec(targetWidth: 24);
    final image = (await codec.getNextFrame()).image;
    final pixels = await image.toByteData();
    image.dispose();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    if (pixels == null) return 0;

    const hues = 12;
    final weight = List<double>.filled(hues, 0);
    final red = List<double>.filled(hues, 0);
    final green = List<double>.filled(hues, 0);
    final blue = List<double>.filled(hues, 0);
    var seen = 0;
    for (var at = 0; at + 3 < pixels.lengthInBytes; at += 4) {
      if (pixels.getUint8(at + 3) < 128) continue;
      seen++;
      final r = pixels.getUint8(at), g = pixels.getUint8(at + 1), b = pixels.getUint8(at + 2);
      final high = math.max(r, math.max(g, b)), low = math.min(r, math.min(g, b));
      if (high < 50 || high - low < 28) continue;
      final spread = (high - low).toDouble();
      // Where the pixel is on the wheel of colours, from 0 to 6.
      final turn = high == r ? ((g - b) / spread) % 6 : (high == g ? (b - r) / spread + 2 : (r - g) / spread + 4);
      final hue = (turn / 6 * hues).floor() % hues;
      final counts = (spread / high) * (high / 255);
      weight[hue] += counts;
      red[hue] += r * counts;
      green[hue] += g * counts;
      blue[hue] += b * counts;
    }
    var most = 0;
    for (var hue = 1; hue < hues; hue++) {
      if (weight[hue] > weight[most]) most = hue;
    }
    // A cover that is nearly all black, white or grey has no colour to give.
    if (seen == 0 || weight[most] < seen * 0.02) return 0;
    final total = weight[most];
    return ui.Color.fromARGB(
      255,
      (red[most] / total).round(),
      (green[most] / total).round(),
      (blue[most] / total).round(),
    ).toARGB32();
  } on Object {
    return 0;
  }
}

/// The ground a book lies on: its cover's colour, pale on the light page and
/// deep on the dark one, so that the same ink reads on it as on the page.
/// [otherwise] for a book whose cover gave no colour.
///
/// One colour, flat. For a day it ran from a lighter shade into a deeper
/// one; the owner asked for that, saw it, and did not like it (2026-12-05).
/// And a quiet one, not far from the page: it was stronger at first, which
/// the owner found too bright.
Color groundOf(int? colour, {required bool dark, required Color otherwise}) {
  if (colour == null || colour == 0) return otherwise;
  final found = HSLColor.fromColor(Color(colour));
  final muted = math.min(found.saturation, 0.55);
  return (dark
          ? found.withSaturation(muted * 0.42).withLightness(0.15)
          : found.withSaturation(muted * 0.5).withLightness(0.895))
      .toColor();
}

/// The same for the bar over the book's pages, in a shade of its own.
Color barOf(int? colour, {required bool dark, required Color otherwise}) {
  if (colour == null || colour == 0) return otherwise;
  final found = HSLColor.fromColor(Color(colour));
  final muted = math.min(found.saturation, 0.5);
  return (dark
          ? found.withSaturation(muted * 0.5).withLightness(0.165)
          : found.withSaturation(muted * 0.6).withLightness(0.89))
      .toColor();
}
