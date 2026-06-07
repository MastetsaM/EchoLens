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
        },
      };

  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/echolens/settings.json');
  }
}
