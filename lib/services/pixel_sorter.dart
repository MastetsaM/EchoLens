import 'dart:typed_data';

/// Colour cast applied to sorted pixel runs, derived from sound.
///
/// [r], [g], [b] are channel weights in 0..1 (normalised so the peak channel is
/// 1.0 — pass bass/mid/treble normalised by their max). [strength] in 0..1 is
/// how strongly the cast replaces the original colour. The cast keeps each
/// pixel's luminance and tints it toward the sound colour, so bass-heavy sound
/// pushes sorted runs red, treble-heavy pushes them blue.
class SortTint {
  final double r;
  final double g;
  final double b;
  final double strength;

  const SortTint({
    this.r = 1.0,
    this.g = 1.0,
    this.b = 1.0,
    this.strength = 0.0,
  });
}

/// In-place threshold-band pixel sort over an RGBA8888 buffer.
///
/// Contiguous runs of pixels whose luma is within `[loByte, hiByte]` are sorted
/// ascending by luma along the chosen axis; pixels outside the band stay put,
/// which is what gives pixel sorting its characteristic streaked look. A wider
/// band (driven by amplitude at the call site) sorts more of the image.
///
/// [vertical] true sorts columns top→bottom; false sorts rows left→right.
void sortRgba(
  Uint8List rgba,
  int width,
  int height, {
  required int loByte,
  required int hiByte,
  bool vertical = true,
  SortTint tint = const SortTint(),
}) {
  if (width <= 0 || height <= 0 || hiByte <= loByte) return;

  // Precompute luma once (BT.601-ish integer weights: 0.21/0.72/0.07).
  final luma = Uint8List(width * height);
  for (int p = 0, i = 0; i < luma.length; i++, p += 4) {
    luma[i] = (rgba[p] * 54 + rgba[p + 1] * 183 + rgba[p + 2] * 19) >> 8;
  }

  if (vertical) {
    for (int x = 0; x < width; x++) {
      int y = 0;
      while (y < height) {
        final l = luma[y * width + x];
        if (l < loByte || l > hiByte) {
          y++;
          continue;
        }
        final start = y;
        while (y < height) {
          final ll = luma[y * width + x];
          if (ll < loByte || ll > hiByte) break;
          y++;
        }
        _sortRun(rgba, luma, width, x, start, y, vertical: true, tint: tint);
        // (stride is always `width`; `x` is the fixed column.)
      }
    }
  } else {
    for (int y = 0; y < height; y++) {
      int x = 0;
      while (x < width) {
        final l = luma[y * width + x];
        if (l < loByte || l > hiByte) {
          x++;
          continue;
        }
        final start = x;
        while (x < width) {
          final ll = luma[y * width + x];
          if (ll < loByte || ll > hiByte) break;
          x++;
        }
        _sortRun(rgba, luma, width, y, start, x, vertical: false, tint: tint);
      }
    }
  }
}

/// Sort one run [from, to) along the [vertical] axis at fixed coordinate
/// [fixed], then write it back applying [tint]. [stride] is the row stride
/// (always the image width). For vertical sorts [fixed] is the column x and the
/// run walks y; for horizontal sorts [fixed] is the row y and the run walks x.
/// In both cases the linear index is `y * stride + x`.
void _sortRun(
  Uint8List rgba,
  Uint8List luma,
  int stride,
  int fixed,
  int from,
  int to, {
  required bool vertical,
  required SortTint tint,
}) {
  final n = to - from;
  if (n < 2) return;

  // Gather (luma, packed RGBA) for the run.
  final keys = Int32List(n);
  final packed = Int32List(n);
  for (int k = 0; k < n; k++) {
    final idx =
        vertical ? (from + k) * stride + fixed : fixed * stride + (from + k);
    final p = idx * 4;
    keys[k] = luma[idx];
    packed[k] =
        (rgba[p] << 24) | (rgba[p + 1] << 16) | (rgba[p + 2] << 8) | rgba[p + 3];
  }

  // Sort indices by luma ascending (insertion sort is fine for short runs;
  // most runs are short and the data is partially ordered).
  final order = List<int>.generate(n, (i) => i, growable: false);
  order.sort((a, b) => keys[a] - keys[b]);

  final hasTint = tint.strength > 0.001;
  for (int k = 0; k < n; k++) {
    final src = packed[order[k]];
    int r = (src >> 24) & 0xFF;
    int g = (src >> 16) & 0xFF;
    int b = (src >> 8) & 0xFF;
    final a = src & 0xFF;

    if (hasTint) {
      final lum = (r * 54 + g * 183 + b * 19) >> 8;
      final s = tint.strength;
      r = (r * (1 - s) + lum * tint.r * s).round().clamp(0, 255).toInt();
      g = (g * (1 - s) + lum * tint.g * s).round().clamp(0, 255).toInt();
      b = (b * (1 - s) + lum * tint.b * s).round().clamp(0, 255).toInt();
    }

    final idx =
        vertical ? (from + k) * stride + fixed : fixed * stride + (from + k);
    final p = idx * 4;
    rgba[p] = r;
    rgba[p + 1] = g;
    rgba[p + 2] = b;
    rgba[p + 3] = a;
  }
}
