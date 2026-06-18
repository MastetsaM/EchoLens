import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:record/record.dart';

import 'settings_service.dart';
import 'sound_frame.dart';

class AudioService {
  // ── Constants ──────────────────────────────────────────────────────────────

  static const int _sampleRate = 44100;
  static const int _windowSize = 1024; // ~23 ms per window → ~43 fps analysis

  // Bin boundaries for frequency bands.
  // Hz per bin = 44100 / 1024 ≈ 43.07 Hz
  // Bass:   bins  0– 5  →   0– 258 Hz  (covers 20–250 Hz)
  // Mid:    bins  6–92  → 258–4005 Hz  (covers 250–4000 Hz)
  // Treble: bins 93–255 → 4005–10764 Hz
  static const int _bassEnd = 6;
  static const int _midEnd = 93;
  static const int _spectrumBins = 256;

  // ── State ──────────────────────────────────────────────────────────────────

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _sub;

  final _ampCtrl = StreamController<double>.broadcast();
  final _frameCtrl = StreamController<SoundFrame>.broadcast();

  /// Normalised amplitude stream (0.0–1.0). Backward-compatible with all
  /// existing widgets — nothing that consumes this stream changes.
  Stream<double> get amplitudeStream => _ampCtrl.stream;

  /// Full audio analysis frame for the shader renderer.
  Stream<SoundFrame> get soundFrameStream => _frameCtrl.stream;

  // PCM sample accumulation buffer (int16 values as Dart ints)
  final _buf = <int>[];

  // Precomputed Hann window coefficients
  late final List<double> _hann;

  // FFT scratch buffers (reused each frame — no allocation on hot path)
  final _re = List<double>.filled(_windowSize, 0.0);
  final _im = List<double>.filled(_windowSize, 0.0);

  // Amplitude smoothing
  double _smoothedAmp = 0.0;

  // Beat detection
  double _beat = 0.0;
  double _rmsAvg = 0.01; // slow-moving RMS average for onset threshold

  // Running maxima for band + spectrum normalisation (slow decay keeps
  // headroom even when the mix changes — avoids clipping to 1.0 constantly)
  double _maxBass = 0.01;
  double _maxMid = 0.01;
  double _maxTreble = 0.01;
  double _maxMag = 0.01;

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  AudioService() {
    _hann = List.generate(_windowSize, (n) {
      return 0.5 * (1.0 - math.cos(2.0 * math.pi * n / (_windowSize - 1)));
    });
  }

  Future<void> start() async {
    _recorder = AudioRecorder();
    final stream = await _recorder!.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: _sampleRate,
        numChannels: 1,
      ),
    );
    _sub = stream.listen(
      _onBytes,
      onError: (Object e) {
        if (!_ampCtrl.isClosed) _ampCtrl.addError(e);
        if (!_frameCtrl.isClosed) _frameCtrl.addError(e);
      },
    );
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _recorder?.stop();
    _recorder?.dispose();
    _recorder = null;
    _buf.clear();
    _pcmSink?.close();
    _pcmSink = null;
    if (!_ampCtrl.isClosed) _ampCtrl.close();
    if (!_frameCtrl.isClosed) _frameCtrl.close();
  }

  // ── PCM ingestion ──────────────────────────────────────────────────────────

  // Optional raw-PCM capture to a file, used to give Pixel Sort videos their
  // audio track (the bytes are already s16le mono 44.1k — ffmpeg reads them
  // directly with `-f s16le -ar 44100 -ac 1`).
  IOSink? _pcmSink;

  /// Begin writing the live PCM to [path]. Call [stopPcmCapture] to finish.
  void startPcmCapture(String path) {
    _pcmSink = File(path).openWrite();
  }

  Future<void> stopPcmCapture() async {
    final sink = _pcmSink;
    _pcmSink = null;
    await sink?.flush();
    await sink?.close();
  }

  void _onBytes(Uint8List bytes) {
    _pcmSink?.add(bytes);
    // PCM16 little-endian: 2 bytes per sample
    for (int i = 0; i + 1 < bytes.length; i += 2) {
      int v = bytes[i] | (bytes[i + 1] << 8);
      if (v >= 0x8000) v -= 0x10000; // sign-extend to Dart int
      _buf.add(v);
    }
    // Process every complete window; discard consumed samples
    while (_buf.length >= _windowSize) {
      _analyze();
      _buf.removeRange(0, _windowSize);
    }
  }

  // ── Analysis ───────────────────────────────────────────────────────────────

  void _analyze() {
    final s = SettingsService.instance;

    // Apply Hann window and compute RMS in a single pass
    double sumSq = 0.0;
    for (int i = 0; i < _windowSize; i++) {
      final f = _buf[i] / 32768.0; // normalise int16 → -1.0..1.0
      sumSq += f * f;
      _re[i] = f * _hann[i];
      _im[i] = 0.0;
    }
    final rms = math.sqrt(sumSq / _windowSize);

    // PCM RMS values for typical speech are 0.01–0.15 — much smaller than the
    // 0–1 range the sensitivity slider was designed for (old noise_meter used
    // normalised dB). Apply a power curve to spread the useful range across 0–1:
    //   quiet speech (rms ≈ 0.02) → scaled ≈ 0.27
    //   normal speech (rms ≈ 0.05) → scaled ≈ 0.39
    //   loud / clap  (rms ≈ 0.30) → scaled ≈ 0.74
    final scaled = math.pow(rms, 0.4).toDouble().clamp(0.0, 1.0);

    // Sensitivity gate and exponential smoothing (same semantics as before).
    final sensitive = (scaled - s.sensitivity).clamp(0.0, 1.0) /
        (1.0 - s.sensitivity).clamp(0.01, 1.0);
    _smoothedAmp =
        s.smoothing * _smoothedAmp + (1.0 - s.smoothing) * sensitive;
    if (!_ampCtrl.isClosed) _ampCtrl.add(_smoothedAmp);

    // Beat onset: fire when current RMS is 1.5× the slow average and the
    // previous beat has mostly decayed (< 0.1) to avoid double-triggering.
    if (rms > _rmsAvg * 1.5 && _beat < 0.1) {
      _beat = 1.0;
    } else {
      _beat *= 0.85; // decay to 0 in ~200 ms at 43 fps
    }
    _rmsAvg = 0.97 * _rmsAvg + 0.03 * rms;

    // FFT
    _fftInPlace(_re, _im, _windowSize);

    // Magnitude bins + band energy accumulation
    double bass = 0.0, mid = 0.0, treble = 0.0;
    final rawSpectrum = Float32List(_spectrumBins);
    for (int i = 0; i < _spectrumBins; i++) {
      final mag = math.sqrt(_re[i] * _re[i] + _im[i] * _im[i]);
      rawSpectrum[i] = mag;
      if (i < _bassEnd) {
        bass += mag;
      } else if (i < _midEnd) {
        mid += mag;
      } else {
        treble += mag;
      }
    }

    // Update running maxima with very slow decay so they stay relevant across
    // quiet passages without resetting to zero.
    _maxBass = math.max(_maxBass * 0.999, math.max(bass, 0.001));
    _maxMid = math.max(_maxMid * 0.999, math.max(mid, 0.001));
    _maxTreble = math.max(_maxTreble * 0.999, math.max(treble, 0.001));

    double localMax = 0.001;
    for (int i = 0; i < _spectrumBins; i++) {
      if (rawSpectrum[i] > localMax) localMax = rawSpectrum[i];
    }
    _maxMag = math.max(_maxMag * 0.999, localMax);

    // Normalise
    final normSpectrum = Float32List(_spectrumBins);
    for (int i = 0; i < _spectrumBins; i++) {
      normSpectrum[i] = (rawSpectrum[i] / _maxMag).clamp(0.0, 1.0);
    }

    if (!_frameCtrl.isClosed) {
      _frameCtrl.add(SoundFrame(
        amplitude: _smoothedAmp,
        bass: (bass / _maxBass).clamp(0.0, 1.0),
        mid: (mid / _maxMid).clamp(0.0, 1.0),
        treble: (treble / _maxTreble).clamp(0.0, 1.0),
        beat: _beat.clamp(0.0, 1.0),
        spectrum: normSpectrum,
      ));
    }
  }

  // ── Cooley-Tukey radix-2 in-place FFT ─────────────────────────────────────

  void _fftInPlace(List<double> re, List<double> im, int n) {
    // Bit-reversal permutation
    int j = 0;
    for (int i = 1; i < n; i++) {
      int bit = n >> 1;
      while ((j & bit) != 0) {
        j ^= bit;
        bit >>= 1;
      }
      j ^= bit;
      if (i < j) {
        double t = re[i]; re[i] = re[j]; re[j] = t;
        t = im[i]; im[i] = im[j]; im[j] = t;
      }
    }
    // Butterfly passes
    for (int len = 2; len <= n; len <<= 1) {
      final ang = -2.0 * math.pi / len;
      final wRe = math.cos(ang);
      final wIm = math.sin(ang);
      for (int i = 0; i < n; i += len) {
        double curRe = 1.0, curIm = 0.0;
        for (int k = 0; k < len ~/ 2; k++) {
          final uRe = re[i + k];
          final uIm = im[i + k];
          final vRe = re[i + k + len ~/ 2] * curRe - im[i + k + len ~/ 2] * curIm;
          final vIm = re[i + k + len ~/ 2] * curIm + im[i + k + len ~/ 2] * curRe;
          re[i + k] = uRe + vRe;
          im[i + k] = uIm + vIm;
          re[i + k + len ~/ 2] = uRe - vRe;
          im[i + k + len ~/ 2] = uIm - vIm;
          final nr = curRe * wRe - curIm * wIm;
          curIm = curRe * wIm + curIm * wRe;
          curRe = nr;
        }
      }
    }
  }
}
