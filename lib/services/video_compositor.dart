typedef AmplitudeEntry = ({double amplitude, int ms});

/// Video effect compositing is not yet implemented for shader-based effects.
/// Shader rendering into an offscreen GL buffer and ffmpeg overlay will be
/// added in a future phase. For now, videos are saved without the effect baked in.
class VideoCompositor {
  static Future<String> composite({
    required String videoPath,
    required List<AmplitudeEntry> timeline,
    required int videoWidth,
    required int videoHeight,
  }) async {
    return videoPath;
  }
}
