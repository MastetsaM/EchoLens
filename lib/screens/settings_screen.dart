import 'package:flutter/material.dart';
import '../services/event_log.dart';
import '../services/settings_service.dart';
import 'usability_test_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _s = SettingsService.instance;

  @override
  void initState() {
    super.initState();
    EventLog.instance.log('settings_open');
  }

  Widget _soundSection() {
    return _Section(
      title: 'Sound',
      children: [
        _SliderTile(
          label: 'Sensitivity',
          hint: 'How loud before effects react',
          value: _s.sensitivity,
          min: 0,
          max: 1,
          divisions: 20,
          format: (v) => '${(v * 100).round()}%',
          onChanged: (v) => setState(() => _s.sensitivity = v),
          onChangeEnd: (_) => _s.save(),
        ),
        _SliderTile(
          label: 'Smoothing',
          hint: 'Left = instant · Right = gradual',
          value: _s.smoothing,
          min: 0,
          max: 0.95,
          divisions: 19,
          format: (v) => v.toStringAsFixed(2),
          onChanged: (v) => setState(() => _s.smoothing = v),
          onChangeEnd: (_) => _s.save(),
        ),
        _SliderTile(
          label: 'dB floor',
          hint: 'Minimum decibel level (silence)',
          value: _s.dbMin.toDouble(),
          min: 0,
          max: 60,
          divisions: 12,
          format: (v) => '${v.round()} dB',
          onChanged: (v) =>
              setState(() => _s.dbMin = v.round().clamp(0, _s.dbMax - 1)),
          onChangeEnd: (_) => _s.save(),
        ),
        _SliderTile(
          label: 'dB ceiling',
          hint: 'Maximum decibel level (loud)',
          value: _s.dbMax.toDouble(),
          min: 40,
          max: 120,
          divisions: 16,
          format: (v) => '${v.round()} dB',
          onChanged: (v) =>
              setState(() => _s.dbMax = v.round().clamp(_s.dbMin + 1, 120)),
          onChangeEnd: (_) => _s.save(),
        ),
      ],
    );
  }

  Widget _generalSection() {
    return _Section(
      title: 'General',
      children: [
        SwitchListTile(
          title: const Text('Haptics', style: TextStyle(color: Colors.white)),
          value: _s.haptics,
          activeThumbColor: const Color(0xFFFFD600),
          onChanged: (v) {
            setState(() => _s.haptics = v);
            _s.save();
          },
        ),
        _SliderTile(
          label: 'Max recording duration',
          value: _s.maxRecordingSeconds.toDouble(),
          min: 10,
          max: 60,
          divisions: 10,
          format: (v) => '${v.round()}s',
          onChanged: (v) =>
              setState(() => _s.maxRecordingSeconds = v.round()),
          onChangeEnd: (_) => _s.save(),
        ),
      ],
    );
  }

  Widget _pixelSortSection() {
    return _Section(
      title: 'Pixel Sort effect',
      children: [
        _SliderTile(
          label: 'Colour intensity',
          hint: 'How strongly sound tints the sorted streaks',
          value: _s.pixelSortIntensity,
          min: 0,
          max: 1,
          divisions: 20,
          format: (v) => '${(v * 100).round()}%',
          onChanged: (v) => setState(() => _s.pixelSortIntensity = v),
          onChangeEnd: (_) => _s.save(),
        ),
        SwitchListTile(
          title: const Text('Sort vertically',
              style: TextStyle(color: Colors.white)),
          subtitle: const Text('On = columns · Off = rows',
              style: TextStyle(color: Colors.white24, fontSize: 11)),
          value: _s.pixelSortVertical,
          activeThumbColor: const Color(0xFFFFD600),
          onChanged: (v) {
            setState(() => _s.pixelSortVertical = v);
            _s.save();
          },
        ),
      ],
    );
  }

  Widget _facilitatorSection() {
    return _Section(
      title: 'Facilitator',
      children: [
        ListTile(
          leading: const Icon(Icons.timer_outlined, color: Colors.white70),
          title: const Text('Session log',
              style: TextStyle(color: Colors.white)),
          subtitle: const Text('Auto-timed milestones · CSV export',
              style: TextStyle(color: Colors.white24, fontSize: 11)),
          trailing: const Icon(Icons.chevron_right, color: Colors.white38),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const UsabilityTestScreen()),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Text('Settings'),
        foregroundColor: Colors.white,
      ),
      body: ListView(
        children: [
          _soundSection(),
          _pixelSortSection(),
          _generalSection(),
          _facilitatorSection(),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

// ── Shared widgets ─────────────────────────────────────────────────────────────

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
          child: Text(
            title.toUpperCase(),
            style: const TextStyle(
              color: Colors.white38,
              fontSize: 12,
              letterSpacing: 1.2,
            ),
          ),
        ),
        ...children,
        const Divider(color: Colors.white12),
      ],
    );
  }
}

class _SliderTile extends StatelessWidget {
  final String label;
  final String? hint;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) format;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  const _SliderTile({
    required this.label,
    this.hint,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.format,
    required this.onChanged,
    required this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(color: Colors.white70)),
              Text(format(value),
                  style:
                      const TextStyle(color: Colors.white38, fontSize: 12)),
            ],
          ),
          if (hint != null)
            Text(hint!,
                style: const TextStyle(color: Colors.white24, fontSize: 11)),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            activeColor: const Color(0xFFFFD600),
            inactiveColor: Colors.white12,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ],
      ),
    );
  }
}
