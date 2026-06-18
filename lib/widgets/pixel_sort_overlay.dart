import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';

import '../services/audio_service.dart';
import '../services/camera_service.dart';
import '../services/frame_converter.dart';
import '../services/pixel_sorter.dart';
import '../services/settings_service.dart';
import '../services/sound_frame.dart';

/// Drives the Pixel Sort effect: pulls camera frames from the image stream,
/// runs the CPU pixel sort with parameters derived from the latest [SoundFrame],
/// and publishes the resulting [ui.Image] via [image].
///
/// The camera image stream is mutually exclusive with `takePicture` and video
/// recording, so the owning screen calls [pause]/[resume] around those.
class PixelSortController {
  PixelSortController({required this.camera, required this.audio});

  final CameraService camera;
  final AudioService audio;

  /// Longest side of the working buffer. The sort cost scales with this, so it
  /// is kept small; the result is upscaled to fill the screen. Tune on device.
  static const int _targetLongSide = 360;

  /// Latest sorted frame, or null until the first frame is processed.
  final ValueNotifier<ui.Image?> image = ValueNotifier<ui.Image?>(null);

  StreamSubscription<SoundFrame>? _soundSub;
  SoundFrame? _frame;
  bool _busy = false; // a frame is being processed — drop newcomers
  bool _active = false; // we want frames (vs paused for capture/recording)

  Future<void> start() async {
    if (_active) return;
    _active = true;
    _soundSub = audio.soundFrameStream.listen((f) => _frame = f);
    await camera.startImageStream(_onFrame);
  }

  Future<void> stop() async {
    _active = false;
    await camera.stopImageStream();
    await _soundSub?.cancel();
    _soundSub = null;
    image.value?.dispose();
    image.value = null;
  }

  /// Temporarily stop the stream (keeps the last image on screen) so the camera
  /// is free for `takePicture`/recording. [resume] restarts it.
  Future<void> pause() => camera.stopImageStream();

  Future<void> resume() async {
    if (_active) await camera.startImageStream(_onFrame);
  }

  void dispose() {
    stop();
    image.dispose();
  }

  void _onFrame(CameraImage img) {
    if (_busy || !_active) return;
    _busy = true;
    _process(img);
  }

  Future<void> _process(CameraImage img) async {
    try {
      final srcW = img.width;
      final srcH = img.height;
      if (srcW == 0 || srcH == 0) return;

      // The image stream is in the sensor's native orientation; rotate by
      // sensorOrientation so the result is upright like CameraPreview. For
      // 90°/270° the upright aspect has width/height swapped.
      final rot = camera.controller.description.sensorOrientation;
      final swap = rot == 90 || rot == 270;
      final uprightW = swap ? srcH : srcW;
      final uprightH = swap ? srcW : srcH;

      // Downsample preserving the upright aspect ratio, longest side == target.
      final scale = _targetLongSide / math.max(uprightW, uprightH);
      final tw = math.max(2, (uprightW * scale).round());
      final th = math.max(2, (uprightH * scale).round());
      final rgba = downsampleToRgba(img, tw, th, rot);

      final s = SettingsService.instance;
      final f = _frame;
      final amp = f?.amplitude ?? 0.0;
      final beat = f?.beat ?? 0.0;

      // Amplitude (with a little beat pulse) widens the luma band that gets
      // sorted: silence ≈ untouched, loud ≈ most of the image sorted.
      final drive = (amp + beat * 0.25).clamp(0.0, 1.0);
      final half = (drive * 127).round();
      final lo = (128 - half).clamp(0, 255);
      final hi = (128 + half).clamp(0, 255);

      // Frequency content tints the sorted runs: bass→red, mid→green, treble→blue.
      final bass = f?.bass ?? 0.0;
      final mid = f?.mid ?? 0.0;
      final treble = f?.treble ?? 0.0;
      final peak = math.max(bass, math.max(mid, treble));
      final tint = peak < 0.01
          ? const SortTint()
          : SortTint(
              r: bass / peak,
              g: mid / peak,
              b: treble / peak,
              strength: (s.pixelSortIntensity * amp).clamp(0.0, 1.0),
            );

      sortRgba(
        rgba,
        tw,
        th,
        loByte: lo,
        hiByte: hi,
        vertical: s.pixelSortVertical,
        tint: tint,
      );

      final next = await _decode(rgba, tw, th);
      final prev = image.value;
      image.value = next;
      prev?.dispose();
    } catch (_) {
      // Drop the frame on any conversion/decoding error; keep the last image.
    } finally {
      _busy = false;
    }
  }

  Future<ui.Image> _decode(Uint8List rgba, int w, int h) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      w,
      h,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }
}

/// Paints the controller's latest sorted image fullscreen, covering the live
/// camera preview underneath. Transparent until the first frame arrives.
class PixelSortOverlay extends StatelessWidget {
  const PixelSortOverlay({super.key, required this.controller});

  final PixelSortController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ui.Image?>(
      valueListenable: controller.image,
      builder: (context, img, _) {
        if (img == null) return const SizedBox.expand();
        return SizedBox.expand(
          child: CustomPaint(painter: _PixelSortPainter(img)),
        );
      },
    );
  }
}

class _PixelSortPainter extends CustomPainter {
  _PixelSortPainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    paintImage(
      canvas: canvas,
      rect: Offset.zero & size,
      image: image,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_PixelSortPainter old) => old.image != image;
}
