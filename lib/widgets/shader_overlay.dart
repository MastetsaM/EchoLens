import 'dart:async';

import 'package:flutter/material.dart';

import '../services/audio_service.dart';
import '../services/shader_renderer.dart';

class ShaderOverlay extends StatefulWidget {
  final AudioService audioService;
  final String assetPath;

  const ShaderOverlay({
    super.key,
    required this.audioService,
    required this.assetPath,
  });

  @override
  State<ShaderOverlay> createState() => _ShaderOverlayState();
}

class _ShaderOverlayState extends State<ShaderOverlay> {
  final _renderer = ShaderRenderer();
  StreamSubscription<dynamic>? _sub;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Defer until we have layout size from context
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (!mounted) return;
    final size = MediaQuery.of(context).size;
    final dpr  = MediaQuery.of(context).devicePixelRatio;
    final w    = (size.width  * dpr).toInt();
    final h    = (size.height * dpr).toInt();
    try {
      await _renderer.initialize(
        assetPath: widget.assetPath,
        width: w,
        height: h,
      );
      _sub = widget.audioService.soundFrameStream.listen((frame) {
        if (_renderer.isReady) _renderer.setSoundFrame(frame);
      });
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  void didUpdateWidget(ShaderOverlay old) {
    super.didUpdateWidget(old);
    if (old.assetPath != widget.assetPath) {
      // Shader switched — restart renderer with new asset
      _sub?.cancel();
      _renderer.dispose();
      _ready = false;
      _error = null;
      _start();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _renderer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      // Shader failed — render nothing, camera still visible underneath
      return const SizedBox.shrink();
    }
    if (!_ready) return const SizedBox.shrink();
    return Texture(textureId: _renderer.textureId);
  }
}
