import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// One logged milestone in a session.
class LoggedEvent {
  final int elapsedMs; // since session start
  final DateTime ts;
  final String event;
  final String detail;
  const LoggedEvent(this.elapsedMs, this.ts, this.event, this.detail);
}

/// App-wide automatic event log for usability sessions.
///
/// Every key action calls [log]; rows are written live to a per-session CSV in
/// external storage (retrievable over USB) and kept in memory for the in-app
/// timeline viewer. Task durations are read afterwards by diffing the
/// `elapsed_ms` column — no manual stopwatch needed.
class EventLog {
  static final EventLog instance = EventLog._();
  EventLog._();

  int participant = 1;
  DateTime _start = DateTime.now();
  File? _file;
  String? currentPath;

  /// Current session's events (cleared on [startSession]).
  final List<LoggedEvent> events = [];

  /// Bumped on every [log] so a viewer can rebuild.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Begin a fresh session for [participantNumber]: rotates the log file and
  /// clears the in-memory timeline.
  Future<void> startSession(int participantNumber) async {
    participant = participantNumber;
    _file = null;
    _start = DateTime.now();
    events.clear();

    try {
      final dir = await _dir();
      final n = _start;
      final stamp =
          '${n.year}${_pad(n.month)}${_pad(n.day)}_${_pad(n.hour)}${_pad(n.minute)}${_pad(n.second)}';
      final file = File('${dir.path}/session_P${participant}_$stamp.csv');
      file.writeAsStringSync('elapsed_ms,timestamp,event,detail\n',
          flush: true);
      _file = file;
      currentPath = file.path;
    } catch (_) {
      // Logging is best-effort; never block the app on it.
    }
    log('session_start', 'participant=$participant');
  }

  void log(String event, [String detail = '']) {
    final now = DateTime.now();
    final elapsed = now.difference(_start).inMilliseconds;
    events.add(LoggedEvent(elapsed, now, event, detail));
    final escaped = '"${detail.replaceAll('"', '""')}"';
    // Append-and-flush per event so the CSV survives the app being killed
    // mid-session (events are infrequent, so the sync write is cheap).
    try {
      _file?.writeAsStringSync(
        '$elapsed,${now.toIso8601String()},$event,$escaped\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {}
    revision.value++;
  }

  Future<Directory> _dir() async {
    final base = await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/sessions');
    await d.create(recursive: true);
    return d;
  }

  static String _pad(int n) => n.toString().padLeft(2, '0');
}
