import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import '../services/media_index_service.dart';
import '../services/settings_service.dart';

class PreviewScreen extends StatefulWidget {
  /// Raw camera photo (no effect).
  final String originalPath;

  /// Screenshot of the camera + shader composited view.
  final String editedPath;

  const PreviewScreen({
    super.key,
    required this.originalPath,
    required this.editedPath,
  });

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  bool _showEdited = true;
  bool _saving = false;

  String get _activePath =>
      _showEdited ? widget.editedPath : widget.originalPath;

  Future<void> _savePhoto() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final dir = await getApplicationDocumentsDirectory();
      final dest =
          '${dir.path}/echolens/media/echolens_${DateTime.now().millisecondsSinceEpoch}.png';
      await Directory('${dir.path}/echolens/media').create(recursive: true);
      await File(_activePath).copy(dest);

      await MediaIndexService.instance.addEntry(
        sourcePath: dest,
        type: 'photo',
        effect: _showEdited ? 'shader' : 'none',
        ext: 'png',
      );

      await Gal.requestAccess();
      try {
        await Gal.putImage(_activePath);
      } catch (_) {}

      // Clean up both temp files.
      await File(widget.originalPath).delete();
      await File(widget.editedPath).delete();

      if (SettingsService.instance.haptics) HapticFeedback.mediumImpact();

      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Saved to gallery')));
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Save failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _discard() async {
    await File(widget.originalPath).delete();
    await File(widget.editedPath).delete();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // Toggle — original vs. with effect
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _ToggleChip(
                    label: 'Original',
                    selected: !_showEdited,
                    onTap: () => setState(() => _showEdited = false),
                  ),
                  const SizedBox(width: 8),
                  _ToggleChip(
                    label: 'With Effect',
                    selected: _showEdited,
                    onTap: () => setState(() => _showEdited = true),
                  ),
                ],
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Image.file(
                  File(_activePath),
                  key: ValueKey(_activePath),
                  fit: BoxFit.contain,
                ),
              ),
            ),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : _discard,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text('Discard'),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _saving ? null : _savePhoto,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFFD600),
                        foregroundColor: Colors.black87,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.black54,
                              ),
                            )
                          : const Text('Save',
                              style:
                                  TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ToggleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding:
            const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFD600) : Colors.white12,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black87 : Colors.white70,
            fontWeight:
                selected ? FontWeight.bold : FontWeight.normal,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
