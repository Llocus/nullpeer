import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';

typedef FrameCapture = Future<Uint8List?> Function();

class ScreenSelfView extends StatefulWidget {
  const ScreenSelfView({super.key, required this.track, this.capture, this.refreshEvery = const Duration(seconds: 2)});

  final MediaStreamTrack track;
  final FrameCapture? capture;
  final Duration refreshEvery;

  @override
  State<ScreenSelfView> createState() => _ScreenSelfViewState();
}

class _ScreenSelfViewState extends State<ScreenSelfView> with WidgetsBindingObserver {
  Uint8List? _frame;
  Timer? _timer;
  bool _capturing = false;

  bool get _appInFront => WidgetsBinding.instance.lifecycleState == null || WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
    _timer = Timer.periodic(widget.refreshEvery, (_) {
      if (!_appInFront) unawaited(_refresh());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<Uint8List?> _captureTrack() async {
    try {
      return (await widget.track.captureFrame()).asUint8List();
    } on Object {
      return null;
    }
  }

  Future<void> _refresh() async {
    if (_capturing) return;
    _capturing = true;
    try {
      final frame = await (widget.capture ?? _captureTrack)();
      if (mounted && frame != null && frame.isNotEmpty) setState(() => _frame = frame);
    } finally {
      _capturing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    return Stack(
      key: const ValueKey('screen_self_view'),
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        if (frame != null)
          Image.memory(frame, fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink())
        else
          const Center(child: Icon(Icons.screen_share_rounded, color: AppColors.neonCyan, size: 40)),
        Positioned(
          left: 6,
          right: 6,
          top: 6,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final roomy = constraints.maxWidth >= 320;
              return Align(
                alignment: Alignment.topCenter,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(8)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      roomy
                          ? tx(
                              en: 'You are sharing your screen. The preview updates while NullPeer is in the background.',
                              pt: 'Você está compartilhando sua tela. A prévia atualiza enquanto o NullPeer está em segundo plano.',
                              es: 'Estás compartiendo tu pantalla. La vista previa se actualiza mientras NullPeer está en segundo plano.',
                            )
                          : tx(en: 'Preview paused', pt: 'Prévia pausada', es: 'Vista previa en pausa'),
                      key: ValueKey(roomy ? 'screen_self_view_note' : 'screen_self_view_badge'),
                      textAlign: TextAlign.center,
                      maxLines: roomy ? 3 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
