import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import '../services/event_log.dart';
import '../services/media_index_service.dart';
import '../services/settings_service.dart';
import '../services/video_compositor.dart';

/// Unified preview screen for photos and videos.
///
/// Photos  — [originalPath]: raw JPEG from takePicture.
///           [editedPath]: PNG screenshot of camera + shader overlay.
///           Toggle switches between the two images.
///
/// Videos  — [originalPath]: raw camera MP4 (with audio, full quality).
///           [editedPath]: ffmpeg-encoded effects MP4 (baked-in overlay).
///           Toggle switches between the two video players.
class MediaPreviewScreen extends StatefulWidget {
  final String originalPath;
  final String? editedPath;
  final bool isVideo;
  final bool effectEnabled;
  final List<AmplitudeEntry> amplitudeLog;

  const MediaPreviewScreen({
    super.key,
    required this.originalPath,
    this.editedPath,
    required this.isVideo,
    required this.effectEnabled,
    this.amplitudeLog = const [],
  });

  @override
  State<MediaPreviewScreen> createState() => _MediaPreviewScreenState();
}

class _MediaPreviewScreenState extends State<MediaPreviewScreen> {
  bool _showEdited = true;
  bool _saving = false;

  // Video — we keep both controllers alive so toggling is instant.
  VideoPlayerController? _originalCtrl;
  VideoPlayerController? _editedCtrl;

  @override
  void initState() {
    super.initState();
    EventLog.instance
        .log('preview_open', widget.isVideo ? 'video' : 'photo');
    _showEdited = widget.effectEnabled;
    if (widget.isVideo) _initVideos();
  }

  Future<void> _initVideos() async {
    _originalCtrl = VideoPlayerController.file(File(widget.originalPath))
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() {});
        if (!_showEdited) {
          _originalCtrl!.play();
          _originalCtrl!.setLooping(true);
        }
      });

    if (widget.editedPath != null) {
      _editedCtrl = VideoPlayerController.file(File(widget.editedPath!))
        ..initialize().then((_) {
          if (!mounted) return;
          setState(() {});
          if (_showEdited) {
            _editedCtrl!.play();
            _editedCtrl!.setLooping(true);
          }
        });
    }
  }

  @override
  void dispose() {
    _originalCtrl?.dispose();
    _editedCtrl?.dispose();
    super.dispose();
  }

  VideoPlayerController? get _activeCtrl =>
      (_showEdited && _editedCtrl != null) ? _editedCtrl : _originalCtrl;

  void _switchToOriginal() {
    if (!_showEdited) return;
    final pos = _activeCtrl?.value.position;
    setState(() => _showEdited = false);
    if (pos != null) _originalCtrl?.seekTo(pos);
    _editedCtrl?.pause();
    _originalCtrl?.play();
  }

  void _switchToEdited() {
    if (_showEdited) return;
    final pos = _activeCtrl?.value.position;
    setState(() => _showEdited = true);
    if (pos != null) _editedCtrl?.seekTo(pos);
    _originalCtrl?.pause();
    _editedCtrl?.play();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final dir = await getApplicationDocumentsDirectory();
      final ext = widget.isVideo ? 'mp4' : 'png';
      final dest =
          '${dir.path}/echolens/media/echolens_${DateTime.now().millisecondsSinceEpoch}.$ext';
      await Directory('${dir.path}/echolens/media').create(recursive: true);

      final source = _showEdited && widget.editedPath != null
          ? widget.editedPath!
          : widget.originalPath;
      await File(source).copy(dest);

      await MediaIndexService.instance.addEntry(
        sourcePath: dest,
        type: widget.isVideo ? 'video' : 'photo',
        effect: _showEdited ? 'shader' : 'none',
        ext: ext,
      );

      await Gal.requestAccess();
      try {
        if (widget.isVideo) {
          await Gal.putVideo(source);
        } else {
          await Gal.putImage(source);
        }
      } catch (_) {}

      await _deleteTemp();
      EventLog.instance
          .log('media_saved', widget.isVideo ? 'video' : 'photo');
      if (SettingsService.instance.haptics) HapticFeedback.mediumImpact();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text(widget.isVideo ? 'Video saved' : 'Saved to gallery')),
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Save failed: $e')));
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _discard() async {
    EventLog.instance.log('media_discarded');
    await _originalCtrl?.setVolume(0);
    await _editedCtrl?.setVolume(0);
    await _deleteTemp();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _deleteTemp() async {
    try {
      await File(widget.originalPath).delete();
    } catch (_) {}
    if (widget.editedPath != null) {
      try {
        await File(widget.editedPath!).delete();
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            if (widget.effectEnabled) _buildToggle(),
            Expanded(child: _buildMedia()),
            _buildActions(),
          ],
        ),
      ),
    );
  }

  Widget _buildToggle() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _ToggleChip(
            label: 'Original',
            selected: !_showEdited,
            onTap: _switchToOriginal,
          ),
          const SizedBox(width: 8),
          _ToggleChip(
            label: 'With Effect',
            selected: _showEdited,
            onTap: _switchToEdited,
          ),
        ],
      ),
    );
  }

  Widget _buildMedia() {
    return widget.isVideo ? _buildVideo() : _buildPhoto();
  }

  Widget _buildPhoto() {
    final path = _showEdited && widget.editedPath != null
        ? widget.editedPath!
        : widget.originalPath;
    return ClipRect(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: Image.file(
          File(path),
          key: ValueKey(path),
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
        ),
      ),
    );
  }

  Widget _buildVideo() {
    final ctrl = _activeCtrl;
    if (ctrl == null || !ctrl.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }
    // Both original and effects are displayed the same way: BoxFit.cover fills
    // the container and clips edges, exactly matching the live camera preview.
    // This eliminates the apparent "zoom" from aspect-ratio differences.
    return GestureDetector(
      onTap: () => setState(() {
        ctrl.value.isPlaying ? ctrl.pause() : ctrl.play();
      }),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: ctrl.value.size.width,
                height: ctrl.value.size.height,
                child: VideoPlayer(ctrl),
              ),
            ),
          ),
          if (!ctrl.value.isPlaying)
            const Center(
              child: Icon(Icons.play_circle_outline,
                  color: Colors.white54, size: 64),
            ),
        ],
      ),
    );
  }

  Widget _buildActions() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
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
              onPressed: _saving ? null : _save,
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
                          strokeWidth: 2, color: Colors.black54),
                    )
                  : const Text('Save',
                      style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ToggleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFD600) : Colors.white12,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black87 : Colors.white70,
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
