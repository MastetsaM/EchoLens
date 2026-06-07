import 'dart:io';
import 'package:path_provider/path_provider.dart';

enum SessionEvent { taskStart, effectSelected, capture, taskEnd }

class SessionLogger {
  final int participantNumber;
  IOSink? _sink;

  SessionLogger(this.participantNumber);

  Future<void> init() async {
    final dir = await getApplicationDocumentsDirectory();
    final now = DateTime.now();
    final date =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final file =
        File('${dir.path}/session_P${participantNumber}_$date.csv');
    final isNew = !await file.exists();
    _sink = file.openWrite(mode: FileMode.append);
    if (isNew) {
      _sink!.writeln('timestamp,event,detail');
    }
  }

  void log(SessionEvent event, {String detail = ''}) {
    final ts = DateTime.now().toIso8601String();
    // Quote detail field so commas/newlines in custom effect names don't break CSV.
    final escaped = '"${detail.replaceAll('"', '""')}"';
    _sink?.writeln('$ts,${event.name},$escaped');
  }

  Future<void> close() async {
    await _sink?.flush();
    await _sink?.close();
    _sink = null;
  }
}
