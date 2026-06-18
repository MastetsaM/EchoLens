import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../services/event_log.dart';
import '../services/media_index_service.dart';

class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  late List<MediaEntry> _entries;

  @override
  void initState() {
    super.initState();
    EventLog.instance.log('gallery_open');
    _entries = MediaIndexService.instance.entries;
  }

  void _refresh() {
    setState(() => _entries = MediaIndexService.instance.entries);
  }

  Future<void> _delete(MediaEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete?'),
        content: Text(
            'Delete this ${entry.type}? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child:
                const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await MediaIndexService.instance.removeEntry(entry.id);
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Text('Gallery'),
        foregroundColor: Colors.white,
      ),
      body: _entries.isEmpty
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.photo_library_outlined,
                      color: Colors.white24, size: 64),
                  SizedBox(height: 16),
                  Text('No captures yet',
                      style: TextStyle(color: Colors.white38)),
                ],
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(2),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 2,
                mainAxisSpacing: 2,
              ),
              itemCount: _entries.length,
              itemBuilder: (context, index) {
                final entry = _entries[index];
                return _Thumbnail(
                  entry: entry,
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => _FullScreenViewer(entry: entry),
                      ),
                    );
                    _refresh();
                  },
                  onDelete: () => _delete(entry),
                );
              },
            ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  final MediaEntry entry;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _Thumbnail({
    required this.entry,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onDelete,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (entry.type == 'photo')
            Image.file(File(entry.path), fit: BoxFit.cover)
          else if (entry.thumbnailPath != null)
            Image.file(File(entry.thumbnailPath!), fit: BoxFit.cover)
          else
            Container(
              color: Colors.grey[900],
              child: const Icon(Icons.videocam,
                  color: Colors.white38, size: 36),
            ),
          if (entry.type == 'video')
            const Positioned(
              bottom: 4,
              right: 4,
              child: Icon(Icons.play_circle_outline,
                  color: Colors.white70, size: 20),
            ),
        ],
      ),
    );
  }
}

// ── Full-screen viewer ────────────────────────────────────────────────────────

class _FullScreenViewer extends StatefulWidget {
  final MediaEntry entry;

  const _FullScreenViewer({required this.entry});

  @override
  State<_FullScreenViewer> createState() => _FullScreenViewerState();
}

class _FullScreenViewerState extends State<_FullScreenViewer> {
  VideoPlayerController? _videoController;

  @override
  void initState() {
    super.initState();
    if (widget.entry.type == 'video') {
      _videoController =
          VideoPlayerController.file(File(widget.entry.path))
            ..initialize().then((_) {
              if (mounted) {
                setState(() {});
                _videoController!.play();
                _videoController!.setLooping(true);
              }
            });
    }
  }

  @override
  void dispose() {
    _videoController?.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete?'),
        content: Text('Delete this ${widget.entry.type}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child:
                const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await MediaIndexService.instance.removeEntry(widget.entry.id);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.entry.effect,
          style: const TextStyle(fontSize: 14, color: Colors.white70),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: _delete,
          ),
        ],
      ),
      body: widget.entry.type == 'photo'
          ? InteractiveViewer(
              child: Center(
                child: Image.file(File(widget.entry.path)),
              ),
            )
          : _buildVideoPlayer(),
    );
  }

  Widget _buildVideoPlayer() {
    final ctrl = _videoController;
    if (ctrl == null || !ctrl.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }
    return GestureDetector(
      onTap: () => setState(() {
        ctrl.value.isPlaying ? ctrl.pause() : ctrl.play();
      }),
      child: Stack(
        alignment: Alignment.center,
        children: [
          AspectRatio(
            aspectRatio: ctrl.value.aspectRatio,
            child: VideoPlayer(ctrl),
          ),
          if (!ctrl.value.isPlaying)
            const Icon(Icons.play_circle_outline,
                color: Colors.white54, size: 72),
        ],
      ),
    );
  }
}
