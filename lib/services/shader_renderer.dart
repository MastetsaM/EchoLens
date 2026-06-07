import 'package:flutter/services.dart';
import 'sound_frame.dart';

/// Platform channel client for the native GL shader renderer.
class ShaderRenderer {
  static const _ch = MethodChannel('pt.isel.ami.echolens/shader_renderer');

  int? _textureId;
  int get textureId => _textureId!;
  bool get isReady => _textureId != null;

  /// [assetPath] — Flutter asset key, e.g. 'assets/shaders/frequency_colour.spv'
  Future<void> initialize({
    required String assetPath,
    required int width,
    required int height,
  }) async {
    _textureId = await _ch.invokeMethod<int>('initialize', {
      'assetPath': assetPath,
      'width': width,
      'height': height,
    });
  }

  /// Push a SoundFrame to the native renderer. Fire-and-forget.
  void setSoundFrame(SoundFrame frame) {
    _ch.invokeMethod<void>('setSoundFrame', {
      'amplitude': frame.amplitude,
      'bass':      frame.bass,
      'mid':       frame.mid,
      'treble':    frame.treble,
      'beat':      frame.beat,
    });
  }

  Future<void> startRecording(String outputPath) async {
    await _ch.invokeMethod<void>('startRecording', {'outputPath': outputPath});
  }

  Future<void> stopRecording() async {
    await _ch.invokeMethod<void>('stopRecording');
  }

  Future<void> dispose() async {
    await _ch.invokeMethod<void>('dispose');
    _textureId = null;
  }
}
