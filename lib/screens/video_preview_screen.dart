import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:video_player/video_player.dart';
import '../services/media_index_service.dart';
import '../services/settings_service.dart';
import '../services/video_compositor.dart';

class VideoPreviewScreen extends StatefulWidget {
  final String filePath;
  final List<AmplitudeEntry> amplitudeLog;
  final bool effectEnabled;
  final int videoWidth;
  final int videoHeight;

  const VideoPreviewScreen({
    super.key,
    required this.filePath,
    this.amplitudeLog = const [],
    this.effectEnabled = true,
    this.videoWidth = 1080,
    this.videoHeight = 1920,
  });

  @override
  State<VideoPreviewScreen> createState() => _VideoPreviewScreenState();
}

class _VideoPreviewScreenState extends State<VideoPreviewScreen> {
  late VideoPlayerController _controller;
  bool _saving = false;
  String _statusMessage = '';

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(widget.filePath))
      ..initialize().then((_) {
        if (mounted) {
          setState(() {});
          _controller.play();
          _controller.setLooping(true);
        }
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _saveVideo() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _statusMessage = 'Saving…';
    });

    try {
      await MediaIndexService.instance.addEntry(
        sourcePath: widget.filePath,
        type: 'video',
        effect: 'shader',
        ext: 'mp4',
      );

      await Gal.requestAccess();
      try {
        await Gal.putVideo(widget.filePath);
      } catch (_) {}

      await File(widget.filePath).delete();

      if (SettingsService.instance.haptics) HapticFeedback.mediumImpact();

      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Video saved')));
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Save failed: $e')));
        setState(() {
          _saving = false;
          _statusMessage = '';
        });
      }
    }
  }

  Future<void> _discard() async {
    // Release audio focus before disposal so the AudioRecorder isn't interrupted.
    await _controller.setVolume(0);
    await File(widget.filePath).delete();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _controller.value.isInitialized
                  ? GestureDetector(
                      onTap: () => setState(() {
                        _controller.value.isPlaying
                            ? _controller.pause()
                            : _controller.play();
                      }),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          AspectRatio(
                            aspectRatio: _controller.value.aspectRatio,
                            child: VideoPlayer(_controller),
                          ),
                          if (!_controller.value.isPlaying)
                            const Icon(Icons.play_circle_outline,
                                color: Colors.white54, size: 64),
                        ],
                      ),
                    )
                  : const Center(child: CircularProgressIndicator()),
            ),
            if (_saving)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(_statusMessage,
                    style: const TextStyle(
                        color: Colors.white70, fontSize: 13)),
              ),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : _discard,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text('Discard'),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _saving ? null : _saveVideo,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFFD600),
                        foregroundColor: Colors.black87,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.black54,
                              ),
                            )
                          : const Text('Save',
                              style:
                                  TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
