import 'dart:typed_data';

/// One frame of audio analysis, emitted ~43 times per second.
/// All values are normalised to 0.0–1.0.
class SoundFrame {
  /// Overall RMS level. Same value as [AudioService.amplitudeStream].
  final double amplitude;

  /// Energy in the 20–250 Hz band (bass).
  final double bass;

  /// Energy in the 250–4000 Hz band (mids).
  final double mid;

  /// Energy in the 4000–10700 Hz band (treble).
  final double treble;

  /// 1.0 on a detected beat onset, decays to 0.0 over ~200 ms.
  final double beat;

  /// 256 normalised FFT magnitude bins.
  /// Bin N covers frequency: N × (44100 / 2) / 256 ≈ N × 86 Hz.
  /// Intended for upload as a 256×1 GL_R32F texture in the shader renderer.
  final Float32List spectrum;

  const SoundFrame({
    required this.amplitude,
    required this.bass,
    required this.mid,
    required this.treble,
    required this.beat,
    required this.spectrum,
  });
}
