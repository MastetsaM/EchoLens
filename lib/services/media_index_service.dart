import 'dart:convert';
import 'dart:io';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:path_provider/path_provider.dart';

class MediaEntry {
  final String id;
  final String path;
  final String type; // 'photo' or 'video'
  final String effect;
  final DateTime timestamp;
  final String? thumbnailPath;

  const MediaEntry({
    required this.id,
    required this.path,
    required this.type,
    required this.effect,
    required this.timestamp,
    this.thumbnailPath,
  });

  factory MediaEntry.fromJson(Map<String, dynamic> json) => MediaEntry(
        id: json['id'] as String,
        path: json['path'] as String,
        type: json['type'] as String,
        effect: json['effect'] as String,
        timestamp: DateTime.parse(json['timestamp'] as String),
        thumbnailPath: json['thumbnailPath'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'path': path,
        'type': type,
        'effect': effect,
        'timestamp': timestamp.toIso8601String(),
        if (thumbnailPath != null) 'thumbnailPath': thumbnailPath,
      };
}

/// Singleton that maintains an index of all EchoLens media saved to the
/// app documents directory. Each saved photo/video is copied here so the
/// in-app gallery works independently of the device gallery.
class MediaIndexService {
  static final MediaIndexService instance = MediaIndexService._();
  MediaIndexService._();

  List<MediaEntry> _entries = [];

  /// Returns entries sorted newest-first, skipping any whose files are missing.
  List<MediaEntry> get entries {
    _entries.removeWhere((e) => !File(e.path).existsSync());
    final copy = List<MediaEntry>.from(_entries);
    copy.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return copy;
  }

  Future<void> load() async {
    try {
      final file = await _indexFile();
      if (!await file.exists()) return;
      final content = await file.readAsString();
      final list = jsonDecode(content) as List<dynamic>;
      _entries = list
          .map((e) => MediaEntry.fromJson(e as Map<String, dynamic>))
          .where((e) => File(e.path).existsSync())
          .toList();
    } catch (_) {
      _entries = [];
    }
  }

  /// Copies [sourcePath] to the app media folder and appends an index entry.
  /// Returns the path of the saved copy.
  Future<String> addEntry({
    required String sourcePath,
    required String type, // 'photo' or 'video'
    required String effect,
    required String ext, // 'png' or 'mp4'
  }) async {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final dir = await _mediaDir();
    final destPath = '${dir.path}/${type}_$id.$ext';

    await File(sourcePath).copy(destPath);

    String? thumbnailPath;
    if (type == 'video') {
      thumbnailPath = '${dir.path}/thumb_$id.jpg';
      await FFmpegKit.execute(
        '-y -i "$destPath" -vframes 1 -q:v 5 "$thumbnailPath"',
      );
      if (!File(thumbnailPath).existsSync()) thumbnailPath = null;
    }

    final entry = MediaEntry(
      id: id,
      path: destPath,
      type: type,
      effect: effect,
      timestamp: DateTime.now(),
      thumbnailPath: thumbnailPath,
    );
    _entries.add(entry);
    await _saveIndex();
    return destPath;
  }

  /// Deletes the file and removes the entry from the index.
  Future<void> removeEntry(String id) async {
    final idx = _entries.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    final entry = _entries[idx];
    _entries.removeAt(idx);
    await _saveIndex();
    try {
      await File(entry.path).delete();
    } catch (_) {}
    if (entry.thumbnailPath != null) {
      try {
        await File(entry.thumbnailPath!).delete();
      } catch (_) {}
    }
  }

  // ── Private ────────────────────────────────────────────────────────────────

  Future<Directory> _mediaDir() async {
    final dir = await getApplicationDocumentsDirectory();
    final media = Directory('${dir.path}/echolens/media');
    if (!await media.exists()) await media.create(recursive: true);
    return media;
  }

  Future<File> _indexFile() async {
    final dir = await _mediaDir();
    return File('${dir.path}/index.json');
  }

  /// Atomic write: .tmp → rename.
  Future<void> _saveIndex() async {
    try {
      final file = await _indexFile();
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode(_entries.map((e) => e.toJson()).toList()),
        flush: true,
      );
      await tmp.rename(file.path);
    } catch (_) {}
  }
}
