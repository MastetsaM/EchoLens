import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// Singleton that loads/saves settings.json from the app documents directory.
/// Call [load] once at startup (in main). All changes take effect immediately
/// in-memory; call [save] to persist (or use the update helpers which save automatically).
class SettingsService {
  static final SettingsService instance = SettingsService._();
  SettingsService._();

  // ── Sound ─────────────────────────────────────────────────────────────────
  double sensitivity = 0.05; // 0.0–1.0 — amplitude threshold before effects react
  double smoothing = 0.8; // exponential smoothing factor
  int dbMin = 30;
  int dbMax = 90;

  // ── General ────────────────────────────────────────────────────────────────
  bool haptics = true;
  int maxRecordingSeconds = 30; // 10–60

  // Whether the user has acknowledged the photosensitivity / flashing-lights
  // warning. Shown once on first launch (see HomeScreen).
  bool photosensitivityAck = false;

  // Current usability-test participant number — tags the auto session log.
  int participant = 1;

  // ── Pixel Sort effect ────────────────────────────────────────────────────
  double pixelSortIntensity = 0.6; // 0.0–1.0 — strength of the sound colour cast
  bool pixelSortVertical = true; // true = sort columns, false = sort rows

  // ─────────────────────────────────────────────────────────────────────────

  Future<void> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final content = await file.readAsString();
      _applyJson(jsonDecode(content) as Map<String, dynamic>);
    } catch (_) {
      // Missing or malformed — keep defaults.
    }
  }

  /// Write to a .tmp file first then rename for atomic write (Risk 8 mitigation).
  Future<void> save() async {
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(_toJson()), flush: true);
      await tmp.rename(file.path);
    } catch (_) {}
  }

  // ── Private ────────────────────────────────────────────────────────────────

  void _applyJson(Map<String, dynamic> json) {
    final sound = json['sound'] as Map<String, dynamic>? ?? {};
    sensitivity = (sound['sensitivity'] as num?)?.toDouble() ?? 0.05;
    smoothing = (sound['smoothing'] as num?)?.toDouble() ?? 0.8;
    dbMin = (sound['dbMin'] as num?)?.toInt() ?? 30;
    dbMax = (sound['dbMax'] as num?)?.toInt() ?? 90;

    final general = json['general'] as Map<String, dynamic>? ?? {};
    haptics = (general['haptics'] as bool?) ?? true;
    maxRecordingSeconds =
        (general['maxRecordingSeconds'] as num?)?.toInt() ?? 30;
    photosensitivityAck = (general['photosensitivityAck'] as bool?) ?? false;
    participant = (general['participant'] as num?)?.toInt() ?? 1;

    final pixelSort = json['pixelSort'] as Map<String, dynamic>? ?? {};
    pixelSortIntensity =
        (pixelSort['intensity'] as num?)?.toDouble() ?? 0.6;
    pixelSortVertical = (pixelSort['vertical'] as bool?) ?? true;
  }

  Map<String, dynamic> _toJson() => {
        'sound': {
          'sensitivity': sensitivity,
          'smoothing': smoothing,
          'dbMin': dbMin,
          'dbMax': dbMax,
        },
        'general': {
          'haptics': haptics,
          'maxRecordingSeconds': maxRecordingSeconds,
          'photosensitivityAck': photosensitivityAck,
          'participant': participant,
        },
        'pixelSort': {
          'intensity': pixelSortIntensity,
          'vertical': pixelSortVertical,
        },
      };

  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/echolens/settings.json');
  }
}
