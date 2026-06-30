import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/event_log.dart';
import '../services/settings_service.dart';
import 'camera_screen.dart';
import 'gallery_screen.dart';
import 'permission_denied_screen.dart';
import 'settings_screen.dart';

const _bgColor = Color(0xFFB00039);
const _accentColor = Color(0xFFFFD600);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    // Show the photosensitivity warning once, on first launch.
    if (!SettingsService.instance.photosensitivityAck) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showPhotosensitivityWarning();
      });
    }
  }

  Future<void> _showPhotosensitivityWarning() async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        icon: const Icon(Icons.warning_amber_rounded,
            color: _accentColor, size: 40),
        title: const Text(
          'Photosensitivity warning',
          style: TextStyle(color: Colors.white),
          textAlign: TextAlign.center,
        ),
        content: const Text(
          'EchoLens overlays flashing, rapidly changing, sound-reactive '
          'visual effects on the camera feed.\n\n'
          'A small percentage of people may experience seizures when exposed '
          'to flashing lights or patterns. If you, or anyone in your family, '
          'has a history of photosensitive epilepsy, do not use this app and '
          'inform the facilitator.\n\n'
          'Stop immediately and consult a doctor if you feel dizziness, '
          'altered vision, disorientation, or any involuntary movement.',
          style: TextStyle(color: Colors.white70, fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              SettingsService.instance.photosensitivityAck = true;
              await SettingsService.instance.save();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('I understand',
                style: TextStyle(
                    color: _accentColor, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _onOpenCamera(BuildContext context) async {
    EventLog.instance.log('tap_camera');
    final cameraStatus = await Permission.camera.request();
    final micStatus = await Permission.microphone.request();

    if (!context.mounted) return;

    if (cameraStatus.isGranted && micStatus.isGranted) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const CameraScreen()),
      );
    } else {
      final denied = cameraStatus.isDenied ? 'Camera' : 'Microphone';
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PermissionDeniedScreen(permissionName: denied),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            children: [
              const Spacer(flex: 2),
              const _EchoLensLogo(),
              const Spacer(flex: 3),
              _HomeButton(
                icon: Icons.camera_alt,
                label: 'Camera',
                onTap: () => _onOpenCamera(context),
              ),
              const SizedBox(height: 16),
              _HomeButton(
                icon: Icons.photo_library_outlined,
                label: 'Gallery',
                onTap: () {
                  EventLog.instance.log('tap_gallery');
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const GalleryScreen()),
                  );
                },
              ),
              const SizedBox(height: 16),
              _HomeButton(
                icon: Icons.settings_outlined,
                label: 'Settings',
                onTap: () {
                  EventLog.instance.log('tap_settings');
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  );
                },
              ),
              const Spacer(flex: 2),
            ],
          ),
        ),
      ),
    );
  }
}

class _EchoLensLogo extends StatelessWidget {
  const _EchoLensLogo();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: const Size(48, 48),
          painter: _SoundWavePainter(),
        ),
        const SizedBox(width: 12),
        const Text(
          'EchoLens',
          style: TextStyle(
            color: Colors.white,
            fontSize: 36,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
      ],
    );
  }
}

class _SoundWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    final center = Offset(size.width / 2, size.height / 2);
    final radii = [size.width * 0.18, size.width * 0.32, size.width * 0.46];

    for (final r in radii) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        -math.pi * 0.6,
        math.pi * 1.2,
        false,
        paint,
      );
    }

    canvas.drawCircle(center, 3, paint..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _HomeButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _HomeButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, color: enabled ? Colors.black87 : Colors.black38),
        label: Text(
          label,
          style: TextStyle(
            color: enabled ? Colors.black87 : Colors.black38,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor:
              enabled ? _accentColor : _accentColor.withAlpha(100),
          foregroundColor: Colors.black87,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          elevation: enabled ? 2 : 0,
        ),
      ),
    );
  }
}
