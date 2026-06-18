import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/event_log.dart';
import '../services/settings_service.dart';

/// Facilitator view for usability sessions. The app logs every milestone
/// automatically (see [EventLog]); this screen lets the facilitator set the
/// participant number, start a fresh session, and read the live timeline with
/// per-step durations — the "how long from here to here" the report needs. The
/// same data is written to a CSV in external storage (USB-retrievable).
class UsabilityTestScreen extends StatefulWidget {
  const UsabilityTestScreen({super.key});

  @override
  State<UsabilityTestScreen> createState() => _UsabilityTestScreenState();
}

class _UsabilityTestScreenState extends State<UsabilityTestScreen> {
  final _participantCtrl =
      TextEditingController(text: '${SettingsService.instance.participant}');

  @override
  void dispose() {
    _participantCtrl.dispose();
    super.dispose();
  }

  Future<void> _startNewSession() async {
    final pid = int.tryParse(_participantCtrl.text.trim()) ?? 1;
    SettingsService.instance.participant = pid;
    await SettingsService.instance.save();
    await EventLog.instance.startSession(pid);
    HapticFeedback.mediumImpact();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Started session for participant $pid')),
      );
    }
  }

  String _secs(int ms) => '${(ms / 1000.0).toStringAsFixed(1)}s';

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFFFD600);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Session log'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                const Text('Participant',
                    style: TextStyle(color: Colors.white70)),
                const SizedBox(width: 12),
                SizedBox(
                  width: 64,
                  child: TextField(
                    controller: _participantCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      isDense: true,
                      enabledBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: Colors.white24),
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                ElevatedButton.icon(
                  onPressed: _startNewSession,
                  icon: const Icon(Icons.fiber_manual_record, size: 16),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black87,
                  ),
                  label: const Text('New session'),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Events are timed automatically. Δ is the time since the '
                'previous step. Also saved as CSV (see path below).',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
            ),
          ),
          const Divider(color: Colors.white12),
          Expanded(
            child: ValueListenableBuilder<int>(
              valueListenable: EventLog.instance.revision,
              builder: (context, _, __) {
                final events = EventLog.instance.events;
                if (events.isEmpty) {
                  return const Center(
                    child: Text('No events yet.',
                        style: TextStyle(color: Colors.white38)),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: events.length,
                  itemBuilder: (context, i) {
                    final e = events[i];
                    final delta =
                        i == 0 ? 0 : e.elapsedMs - events[i - 1].elapsedMs;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 64,
                            child: Text(_secs(e.elapsedMs),
                                style: const TextStyle(
                                    color: Colors.white54,
                                    fontSize: 12)),
                          ),
                          SizedBox(
                            width: 56,
                            child: Text(i == 0 ? '' : '+${_secs(delta)}',
                                style: const TextStyle(
                                    color: accent, fontSize: 12)),
                          ),
                          Expanded(
                            child: Text(
                              e.detail.isEmpty
                                  ? e.event
                                  : '${e.event} · ${e.detail}',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (EventLog.instance.currentPath != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Text('CSV: ${EventLog.instance.currentPath}',
                  style:
                      const TextStyle(color: Colors.white38, fontSize: 11)),
            ),
        ],
      ),
    );
  }
}
