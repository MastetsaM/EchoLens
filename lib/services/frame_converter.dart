import 'dart:typed_data';

import 'package:camera/camera.dart';

/// Downsamples a [CameraImage] to a [targetW]×[targetH] RGBA8888 buffer,
/// rotating by [rotationDegrees] (the camera's `sensorOrientation`) so the
/// output is upright — matching what `CameraPreview` shows. The image stream
/// delivers frames in the sensor's native (usually landscape) orientation, so
/// without this rotation the result is flipped 90° and the aspect is wrong.
///
/// [targetW]/[targetH] must already be in the **upright** aspect (the caller
/// swaps width/height for 90°/270°). Nearest-neighbour sampling — fast and fine
/// for a glitch effect that pixelates anyway. Handles Android YUV420 (3 planes,
/// honouring strides) and the iOS BGRA8888 single-plane case.
Uint8List downsampleToRgba(
  CameraImage image,
  int targetW,
  int targetH,
  int rotationDegrees,
) {
  final out = Uint8List(targetW * targetH * 4);
  final rot = ((rotationDegrees % 360) + 360) % 360;
  if (image.planes.length == 1) {
    _convert(image, targetW, targetH, rot, out, bgra: true);
  } else {
    _convert(image, targetW, targetH, rot, out, bgra: false);
  }
  return out;
}

void _convert(
  CameraImage image,
  int targetW,
  int targetH,
  int rot,
  Uint8List out, {
  required bool bgra,
}) {
  final srcW = image.width;
  final srcH = image.height;

  // YUV plane handles (unused in the BGRA branch).
  final p0 = image.planes[0];
  final b0 = p0.bytes;
  final rs0 = p0.bytesPerRow;

  int o = 0;
  for (int ty = 0; ty < targetH; ty++) {
    for (int tx = 0; tx < targetW; tx++) {
      // Map upright target pixel → source pixel, inverting the rotation.
      int sx, sy;
      switch (rot) {
        case 90:
          sx = ty * srcW ~/ targetH;
          sy = srcH - 1 - (tx * srcH ~/ targetW);
        case 180:
          sx = srcW - 1 - (tx * srcW ~/ targetW);
          sy = srcH - 1 - (ty * srcH ~/ targetH);
        case 270:
          sx = srcW - 1 - (ty * srcW ~/ targetH);
          sy = tx * srcH ~/ targetW;
        default: // 0
          sx = tx * srcW ~/ targetW;
          sy = ty * srcH ~/ targetH;
      }
      sx = sx < 0 ? 0 : (sx >= srcW ? srcW - 1 : sx);
      sy = sy < 0 ? 0 : (sy >= srcH ? srcH - 1 : sy);

      int r, g, b;
      if (bgra) {
        final p = sy * rs0 + sx * 4;
        r = b0[p + 2];
        g = b0[p + 1];
        b = b0[p];
      } else {
        final uPlane = image.planes[1];
        final vPlane = image.planes[2];
        final uvRowStride = uPlane.bytesPerRow;
        final uvPixelStride = uPlane.bytesPerPixel ?? 1;
        final y = b0[sy * rs0 + sx];
        final uvIndex = (sy >> 1) * uvRowStride + (sx >> 1) * uvPixelStride;
        final u = uPlane.bytes[uvIndex] - 128;
        final v = vPlane.bytes[uvIndex] - 128;
        // BT.601 full-range YUV → RGB.
        r = (y + 1.402 * v).round();
        g = (y - 0.344 * u - 0.714 * v).round();
        b = (y + 1.772 * u).round();
      }
      out[o++] = r < 0 ? 0 : (r > 255 ? 255 : r);
      out[o++] = g < 0 ? 0 : (g > 255 ? 255 : g);
      out[o++] = b < 0 ? 0 : (b > 255 ? 255 : b);
      out[o++] = 255;
    }
  }
}
