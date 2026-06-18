import 'package:flutter/material.dart';

/// How an effect is rendered. GL shaders run on the native renderer and only
/// react to sound; [pixelSort] is a Dart CPU effect that transforms the camera
/// image itself (see [[planning/specs/pixel-sort-effect_spec]]).
enum EffectKind { glShader, pixelSort }

class BundledShader {
  final String id;
  final String name;

  /// Flutter asset key for the GLSL source. Empty for non-shader effects.
  final String assetPath;
  final IconData icon;
  final EffectKind kind;

  const BundledShader({
    required this.id,
    required this.name,
    required this.icon,
    this.assetPath = '',
    this.kind = EffectKind.glShader,
  });
}

const bundledShaders = [
  BundledShader(
    id: 'frequency_colour',
    name: 'Frequency Colour',
    assetPath: 'assets/shaders/frequency_colour.frag',
    icon: Icons.palette,
  ),
  BundledShader(
    id: 'amplitude_pixelate',
    name: 'Amplitude Pixelate',
    assetPath: 'assets/shaders/amplitude_pixelate.frag',
    icon: Icons.grid_on,
  ),
  BundledShader(
    id: 'pixel_sort',
    name: 'Pixel Sort',
    icon: Icons.sort,
    kind: EffectKind.pixelSort,
  ),
];

class ShaderPicker extends StatelessWidget {
  final String currentShaderId;
  final void Function(BundledShader shader) onSelect;

  const ShaderPicker({
    super.key,
    required this.currentShaderId,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Text(
              'Select Effect',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            for (final shader in bundledShaders)
              ListTile(
                leading: Icon(
                  shader.icon,
                  color: currentShaderId == shader.id
                      ? const Color(0xFFFFD600)
                      : Colors.white70,
                ),
                title: Text(
                  shader.name,
                  style: TextStyle(
                    color: currentShaderId == shader.id
                        ? const Color(0xFFFFD600)
                        : Colors.white,
                    fontWeight: currentShaderId == shader.id
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
                trailing: currentShaderId == shader.id
                    ? const Icon(Icons.check, color: Color(0xFFFFD600))
                    : null,
                onTap: () {
                  onSelect(shader);
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
    );
  }
}
