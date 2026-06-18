import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/material.dart' show GlobalKey;
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';

typedef ProgressCallback = void Function(double progress);

/// Captures RepaintBoundary frames during video recording and encodes them
/// into an effects-baked MP4 via ffmpeg.
class VideoEffectRecorder {
  final GlobalKey repaintKey;

  Directory? _frameDir;
  int _frameCount = 0;
  Timer? _timer;
  bool _running = false;
  bool _frameCapturing = false;
  DateTime? _startTime;

  VideoEffectRecorder({required this.repaintKey});

  int get frameCount => _frameCount;

  Future<void> start() async {
    final temp = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    _frameDir = Directory('${temp.path}/echolens_fx_$ts');
    await _frameDir!.create();
    _frameCount = 0;
    _running = true;
    _startTime = DateTime.now();
    // ~10fps target — tighter interval so the actual captured fps is higher.
    _timer = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => _captureFrame(),
    );
  }

  Future<void> _captureFrame() async {
    if (!_running || _frameCapturing) return;
    _frameCapturing = true;
    try {
      final boundary = repaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      // 0.5 DPR keeps files small (~200 KB/frame) while keeping the effect readable.
      final img = await boundary.toImage(pixelRatio: 0.5);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return;
      final name = _frameCount.toString().padLeft(6, '0');
      await File('${_frameDir!.path}/f$name.png')
          .writeAsBytes(bytes.buffer.asUint8List());
      _frameCount++;
    } catch (_) {
    } finally {
      _frameCapturing = false;
    }
  }

  Future<void> stop() async {
    _running = false;
    _timer?.cancel();
    // Wait for any in-progress capture to finish.
    while (_frameCapturing) {
      await Future.delayed(const Duration(milliseconds: 20));
    }
  }

  double get _actualFps {
    if (_startTime == null || _frameCount == 0) return 7.0;
    final elapsedSec =
        DateTime.now().difference(_startTime!).inMilliseconds / 1000.0;
    return (_frameCount / elapsedSec).clamp(1.0, 30.0);
  }

  /// Encode captured frames into a new MP4, taking the audio track from either
  /// a camera video ([cameraVideoPath]) or a raw mono s16le 44.1k PCM file
  /// ([audioPcmPath], used by Pixel Sort which has no camera video). If neither
  /// is given the clip is silent.
  ///
  /// Returns the output path on success, null if ffmpeg failed or no frames
  /// were captured.
  Future<String?> compose({
    String? cameraVideoPath,
    String? audioPcmPath,
    required String outputPath,
    ProgressCallback? onProgress,
  }) async {
    if (_frameDir == null || _frameCount == 0) return null;

    final fps = _actualFps;
    final totalFrames = _frameCount;
    final totalMs = (totalFrames / fps * 1000).round();

    // Audio input + mapping vary by source.
    final String audioInput;
    final String audioMap;
    if (audioPcmPath != null) {
      audioInput = '-f s16le -ar 44100 -ac 1 -i $audioPcmPath ';
      audioMap = '-map 1:a:0? ';
    } else if (cameraVideoPath != null) {
      audioInput = '-i $cameraVideoPath ';
      audioMap = '-map 1:a:0? ';
    } else {
      audioInput = '';
      audioMap = '';
    }

    // Input fps matches actual capture rate.
    // Output is forced to 30fps via frame duplication so playback is smooth
    // regardless of how fast each frame was captured.
    final cmd = '-framerate $fps '
        '-i ${_frameDir!.path}/f%06d.png '
        '$audioInput'
        '-r 30 '
        '-c:v libx264 '
        '-pix_fmt yuv420p '
        '-c:a aac '
        '-map 0:v:0 '
        '$audioMap'
        '-shortest '
        '-y '
        '$outputPath';

    final completer = Completer<ReturnCode?>();

    await FFmpegKit.executeAsync(
      cmd,
      (session) async {
        final code = await session.getReturnCode();
        completer.complete(code);
      },
      null,
      (stats) {
        if (onProgress != null && totalMs > 0) {
          final p = (stats.getTime() / totalMs).clamp(0.0, 1.0);
          onProgress(p.toDouble());
        }
      },
    );

    final code = await completer.future;

    // Clean up the temporary frame directory.
    try {
      await _frameDir!.delete(recursive: true);
    } catch (_) {}

    return ReturnCode.isSuccess(code) ? outputPath : null;
  }
}
