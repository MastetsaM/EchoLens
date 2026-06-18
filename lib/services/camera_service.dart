import 'package:camera/camera.dart';

class CameraService {
  late CameraController controller;
  bool _streaming = false;

  /// True while an image stream is active. Image streaming is mutually
  /// exclusive with [takePicture] and video recording on Android, so callers
  /// must stop the stream before those operations.
  bool get isStreaming => _streaming;

  Future<void> init() async {
    final cameras = await availableCameras();
    final back = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );
    controller = CameraController(
      back,
      ResolutionPreset.high,
      enableAudio: true,
      // YUV420 on Android / BGRA8888 on iOS — needed by the Pixel Sort effect's
      // image-stream consumer. Harmless for the rest of the app.
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    await controller.initialize();
  }

  Future<XFile> takePicture() => controller.takePicture();

  Future<void> startRecording() => controller.startVideoRecording();

  Future<XFile> stopRecording() => controller.stopVideoRecording();

  /// Begin delivering camera frames to [onFrame]. No-op if already streaming.
  Future<void> startImageStream(void Function(CameraImage) onFrame) async {
    if (_streaming || !controller.value.isInitialized) return;
    await controller.startImageStream(onFrame);
    _streaming = true;
  }

  /// Stop the image stream. No-op if not streaming. Safe to call repeatedly.
  Future<void> stopImageStream() async {
    if (!_streaming) return;
    _streaming = false;
    try {
      await controller.stopImageStream();
    } catch (_) {
      // Controller may already be torn down; ignore.
    }
  }

  void dispose() {
    _streaming = false;
    controller.dispose();
  }
}
