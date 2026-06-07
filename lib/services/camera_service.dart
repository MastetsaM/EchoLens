import 'package:camera/camera.dart';

class CameraService {
  late CameraController controller;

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
    );
    await controller.initialize();
  }

  Future<XFile> takePicture() => controller.takePicture();

  Future<void> startRecording() => controller.startVideoRecording();

  Future<XFile> stopRecording() => controller.stopVideoRecording();

  void dispose() {
    controller.dispose();
  }
}
