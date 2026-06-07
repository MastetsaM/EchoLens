import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/audio_service.dart';
import '../services/camera_service.dart';
import '../services/session_logger.dart';
import '../services/settings_service.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import '../widgets/shader_overlay.dart';
import '../widgets/shader_picker.dart';
import '../widgets/sound_level_bar.dart';
import 'media_preview_screen.dart';
import 'settings_screen.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  late CameraService _cameraService;
  late AudioService _audioService;
  late SessionLogger _sessionLogger;

  bool _effectEnabled = true;
  bool _hapticArmed = true;
  bool _initialized = false;
  bool _capturing = false;
  BundledShader _shader = bundledShaders.first;
  double _lastAmplitude = 0.0;

  bool _isRecording = false;
  int _recordingSeconds = 30;
  Timer? _recordingTimer;
  Timer? _amplitudeSampleTimer;
  final List<({double amplitude, int ms})> _amplitudeLog = [];
  DateTime? _recordingStartTime;

  // Shader recording: path for the in-progress GL-recorded effects MP4.
  String? _shaderRecordingPath;
  bool _isEncoding = false;
  double _encodingProgress = 0.0;

  // Calls the same platform channel the ShaderOverlay's renderer listens to.
  static const _shaderCh =
      MethodChannel('pt.isel.ami.echolens/shader_renderer');

  // Outer boundary: camera + shader overlay (for the "with effect" screenshot).
  final _repaintKeyEdited = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cameraService = CameraService();
    _audioService = AudioService();
    _sessionLogger = SessionLogger(1);
    _init();
  }

  Future<void> _init() async {
    try {
      await _cameraService.init();
      await Future.delayed(const Duration(milliseconds: 300));
      await _audioService.start();
      await _sessionLogger.init();
      _sessionLogger.log(SessionEvent.taskStart);
      if (mounted) setState(() => _initialized = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to start camera or mic: $e')),
        );
        Navigator.of(context).pop();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissionsStillGranted();
    }
  }

  Future<void> _checkPermissionsStillGranted() async {
    final cam = await Permission.camera.status;
    final mic = await Permission.microphone.status;
    if (cam.isDenied || mic.isDenied) {
      _audioService.stop();
      _cameraService.dispose();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Permission revoked. Please re-enable in Settings.'),
          ),
        );
        Navigator.of(context).pop();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordingTimer?.cancel();
    _amplitudeSampleTimer?.cancel();
    if (_isRecording) {
      _cameraService.stopRecording().then((_) {}).catchError((_) {});
    }
    if (_shaderRecordingPath != null) {
      _shaderCh.invokeMethod<void>('stopRecording');
    }
    _sessionLogger.log(SessionEvent.taskEnd);
    _sessionLogger.close();
    _audioService.stop();
    _cameraService.dispose();
    super.dispose();
  }

  void _onTap() => setState(() => _effectEnabled = !_effectEnabled);

  Future<void> _capturePhoto() async {
    if (_capturing || _isRecording ||
        !_cameraService.controller.value.isInitialized) {
      return;
    }
    setState(() => _capturing = true);

    final dpr = MediaQuery.of(context).devicePixelRatio;
    final editedBoundary = _repaintKeyEdited.currentContext!
        .findRenderObject()! as RenderRepaintBoundary;

    try {
      // Run camera capture and GPU screenshot in parallel.
      final results = await Future.wait([
        _cameraService.takePicture(),
        editedBoundary.toImage(pixelRatio: dpr),
      ]);
      final originalFile = results[0] as XFile;
      final editedImage = results[1] as ui.Image;

      final byteData =
          await editedImage.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final dir = await getTemporaryDirectory();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final editedPath = '${dir.path}/echolens_edited_$ts.png';
      await File(editedPath).writeAsBytes(bytes);

      _sessionLogger.log(SessionEvent.capture);
      if (SettingsService.instance.haptics) HapticFeedback.mediumImpact();

      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MediaPreviewScreen(
              originalPath: originalFile.path,
              editedPath: editedPath,
              isVideo: false,
              effectEnabled: _effectEnabled,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Capture failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _startRecording() async {
    if (_isRecording || _capturing) return;
    try {
      await _cameraService.startRecording();
      if (_effectEnabled) {
        final dir = await getTemporaryDirectory();
        final ts = DateTime.now().millisecondsSinceEpoch;
        _shaderRecordingPath = '${dir.path}/echolens_shader_$ts.mp4';
        await _shaderCh.invokeMethod<void>(
            'startRecording', {'outputPath': _shaderRecordingPath});
      }
      _amplitudeLog.clear();
      _recordingStartTime = DateTime.now();
      final maxSecs = SettingsService.instance.maxRecordingSeconds;
      setState(() {
        _isRecording = true;
        _recordingSeconds = maxSecs;
      });
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) { timer.cancel(); return; }
        setState(() => _recordingSeconds--);
        if (_recordingSeconds <= 0) { timer.cancel(); _stopRecording(); }
      });
      _amplitudeSampleTimer =
          Timer.periodic(const Duration(milliseconds: 100), (_) {
        final ms = DateTime.now().difference(_recordingStartTime!).inMilliseconds;
        _amplitudeLog.add((amplitude: _lastAmplitude, ms: ms));
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not start recording.')),
        );
      }
    }
  }

  Future<void> _stopRecording() async {
    if (!_isRecording) return;
    _recordingTimer?.cancel();
    _amplitudeSampleTimer?.cancel();
    setState(() => _isRecording = false);
    try {
      // Signal shader to stop first, give the GL thread time to finalise the file.
      if (_shaderRecordingPath != null) {
        await _shaderCh.invokeMethod<void>('stopRecording');
        await Future.delayed(const Duration(milliseconds: 800));
      }
      final file = await _cameraService.stopRecording();
      if (SettingsService.instance.haptics) HapticFeedback.mediumImpact();

      // Blend shader.mp4 (effect on black bg) on top of camera.mp4 using screen mode:
      //   black pixels in shader = transparent → camera shows through
      //   coloured pixels in shader = effect adds on top of camera
      // scale2ref resizes the shader to match the camera video dimensions exactly.
      String? effectsPath;
      final shaderPath = _shaderRecordingPath;
      _shaderRecordingPath = null;
      if (shaderPath != null) {
        final shaderFile = File(shaderPath);
        final shaderExists = await shaderFile.exists() &&
            await shaderFile.length() > 1024; // sanity: at least 1 KB
        if (shaderExists) {
          setState(() { _isEncoding = true; _encodingProgress = 0.0; });
          final dir = await getTemporaryDirectory();
          final ts = DateTime.now().millisecondsSinceEpoch;
          final outPath = '${dir.path}/echolens_fx_$ts.mp4';

          final session = await FFmpegKit.execute(
            '-i ${file.path} '
            '-i $shaderPath '
            '-filter_complex '
            '"[1:v][0:v]scale2ref[s][c];[c][s]blend=all_mode=screen:shortest=1[v]" '
            '-map "[v]" -map 0:a? '
            '-c:v libx264 -pix_fmt yuv420p -c:a aac '
            '-y $outPath',
          );
          final code = await session.getReturnCode();
          effectsPath = ReturnCode.isSuccess(code) ? outPath : null;
          if (mounted) setState(() => _isEncoding = false);
        }
        try { await shaderFile.delete(); } catch (_) {}
      }

      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MediaPreviewScreen(
              originalPath: file.path,
              editedPath: effectsPath,
              isVideo: true,
              effectEnabled: effectsPath != null,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isEncoding = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Recording failed: $e')),
        );
      }
    }
  }

  void _handleAmplitude(double amplitude) {
    _lastAmplitude = amplitude;
    if (!SettingsService.instance.haptics) return;
    if (amplitude > 0.75 && _hapticArmed) {
      HapticFeedback.lightImpact();
      _hapticArmed = false;
    } else if (amplitude < 0.5) {
      _hapticArmed = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: _onTap,
        child: StreamBuilder<double>(
          stream: _audioService.amplitudeStream,
          initialData: 0.0,
          builder: (context, snapshot) {
            final amplitude = snapshot.data ?? 0.0;
            _handleAmplitude(amplitude);
            final ctrl = _cameraService.controller;
            return Stack(
              fit: StackFit.expand,
              children: [
                // Outer boundary captures camera + shader (edited screenshot).
                RepaintBoundary(
                  key: _repaintKeyEdited,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (ctrl.value.isInitialized)
                        SizedBox.expand(
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: ctrl.value.previewSize!.height,
                              height: ctrl.value.previewSize!.width,
                              child: CameraPreview(ctrl),
                            ),
                          ),
                        ),
                      if (_effectEnabled)
                        ShaderOverlay(
                          audioService: _audioService,
                          assetPath: _shader.assetPath,
                        ),
                    ],
                  ),
                ),
                Positioned(
                  top: MediaQuery.of(context).padding.top + 8,
                  right: 12,
                  child: IconButton(
                    icon: const Icon(Icons.settings, color: Colors.white70),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsScreen()),
                    ),
                  ),
                ),
                SoundLevelBar(amplitude: amplitude),
                if (_isRecording)
                  Positioned(
                    top: 24,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.red.withAlpha(200),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.circle,
                                color: Colors.white, size: 10),
                            const SizedBox(width: 6),
                            Text(
                              '${_recordingSeconds}s',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  bottom: 32,
                  left: 0,
                  right: 0,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        onPressed: _isRecording
                            ? null
                            : () {
                                showModalBottomSheet<void>(
                                  context: context,
                                  backgroundColor: const Color(0xFF1A1A1A),
                                  shape: const RoundedRectangleBorder(
                                    borderRadius: BorderRadius.vertical(
                                        top: Radius.circular(16)),
                                  ),
                                  builder: (_) => ShaderPicker(
                                    currentShaderId: _shader.id,
                                    onSelect: (shader) {
                                      setState(() => _shader = shader);
                                      _sessionLogger.log(
                                          SessionEvent.effectSelected,
                                          detail: shader.name);
                                    },
                                  ),
                                );
                              },
                        icon: Icon(Icons.auto_awesome,
                            color:
                                _isRecording ? Colors.white38 : Colors.white,
                            size: 28),
                      ),
                      const SizedBox(width: 24),
                      GestureDetector(
                        onTap: _capturePhoto,
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border:
                                Border.all(color: Colors.white, width: 4),
                            color: Colors.white24,
                          ),
                          child: _capturing
                              ? const Padding(
                                  padding: EdgeInsets.all(20),
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(Icons.camera_alt,
                                  color: _isRecording
                                      ? Colors.white38
                                      : Colors.white,
                                  size: 32),
                        ),
                      ),
                      const SizedBox(width: 24),
                      GestureDetector(
                        onTap: _isRecording ? _stopRecording : _startRecording,
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border:
                                Border.all(color: Colors.white, width: 2),
                            color: _isRecording ? Colors.red : Colors.white24,
                          ),
                          child: Icon(
                            _isRecording ? Icons.stop : Icons.videocam,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Encoding progress overlay — shown while ffmpeg runs.
                if (_isEncoding)
                  Positioned.fill(
                    child: Container(
                      color: Colors.black87,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 64,
                              height: 64,
                              child: CircularProgressIndicator(
                                value: _encodingProgress > 0
                                    ? _encodingProgress
                                    : null,
                                color: const Color(0xFFFFD600),
                                strokeWidth: 5,
                              ),
                            ),
                            const SizedBox(height: 20),
                            Text(
                              _encodingProgress > 0
                                  ? 'Adding effects… ${(_encodingProgress * 100).round()}%'
                                  : 'Adding effects…',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 16),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
