import 'dart:typed_data';

import 'package:echolens/services/pixel_sorter.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds an RGBA buffer of grayscale pixels from a list of luma values laid
/// out row-major. For grayscale (r==g==b==v), the integer luma equals v.
Uint8List gray(List<int> values) {
  final out = Uint8List(values.length * 4);
  for (int i = 0; i < values.length; i++) {
    final p = i * 4;
    out[p] = values[i];
    out[p + 1] = values[i];
    out[p + 2] = values[i];
    out[p + 3] = 255;
  }
  return out;
}

List<int> lumaOf(Uint8List rgba) =>
    [for (int p = 0; p < rgba.length; p += 4) rgba[p]];

void main() {
  group('sortRgba', () {
    test('vertical full-band sort orders a column ascending by luma', () {
      // width=1, height=4 → the column is the whole buffer.
      final buf = gray([200, 50, 150, 100]);
      sortRgba(buf, 1, 4, loByte: 0, hiByte: 255, vertical: true);
      expect(lumaOf(buf), [50, 100, 150, 200]);
    });

    test('horizontal full-band sort orders a row ascending by luma', () {
      final buf = gray([200, 50, 150, 100]);
      sortRgba(buf, 4, 1, loByte: 0, hiByte: 255, vertical: false);
      expect(lumaOf(buf), [50, 100, 150, 200]);
    });

    test('pixels outside the threshold band stay in place', () {
      // 50 is below the band [60,255] → it anchors and is not moved; the two
      // runs around it are sorted independently.
      final buf = gray([200, 50, 150, 100]);
      sortRgba(buf, 1, 4, loByte: 60, hiByte: 255, vertical: true);
      expect(lumaOf(buf), [200, 50, 100, 150]);
    });

    test('empty band (hi <= lo) leaves the buffer untouched', () {
      final buf = gray([200, 50, 150, 100]);
      final before = Uint8List.fromList(buf);
      sortRgba(buf, 1, 4, loByte: 128, hiByte: 128, vertical: true);
      expect(buf, before);
    });

    test('full-strength tint recolours sorted runs toward the sound colour', () {
      // strength 1.0 with a pure-red tint maps each pixel to (luma, 0, 0).
      final buf = gray([100, 200]);
      sortRgba(
        buf,
        1,
        2,
        loByte: 0,
        hiByte: 255,
        vertical: true,
        tint: const SortTint(r: 1, g: 0, b: 0, strength: 1),
      );
      // Sorted ascending: 100 then 200, each tinted red.
      expect([buf[0], buf[1], buf[2]], [100, 0, 0]);
      expect([buf[4], buf[5], buf[6]], [200, 0, 0]);
    });
  });
}
