import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/platform/desktop_window.dart';

Future<void> openFullscreenStream(BuildContext context, {required WidgetBuilder video, required String title, Widget? controls}) async {
  final mobile = !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
  if (mobile) {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
  } else {
    unawaited(DesktopWindow.setFullscreen(true));
  }
  try {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => FullscreenStream(video: video, title: title, controls: controls),
      ),
    );
  } finally {
    if (mobile) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values));
      unawaited(SystemChrome.setPreferredOrientations(const []));
    } else {
      unawaited(DesktopWindow.setFullscreen(false));
    }
  }
}

class FullscreenStream extends StatefulWidget {
  const FullscreenStream({super.key, required this.video, required this.title, this.controls});

  final WidgetBuilder video;
  final String title;
  final Widget? controls;

  @override
  State<FullscreenStream> createState() => _FullscreenStreamState();
}

class _FullscreenStreamState extends State<FullscreenStream> {
  final TransformationController _zoom = TransformationController();
  Offset _lastTap = Offset.zero;
  bool _hint = true;
  Timer? _hintTimer;
  bool _landscape = false;

  bool get _isMobile => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    _hintTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _hint = false);
    });
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _zoom.dispose();
    super.dispose();
  }

  void _rotate() {
    setState(() => _landscape = !_landscape);
    SystemChrome.setPreferredOrientations(
      _landscape ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : const [DeviceOrientation.portraitUp],
    );
  }

  void _toggleZoom() {
    if (_zoom.value.getMaxScaleOnAxis() > 1.05) {
      _zoom.value = Matrix4.identity();
      return;
    }
    const target = 3.0;
    final p = _lastTap;
    _zoom.value = Matrix4.identity()
      ..translateByDouble(-p.dx * (target - 1), -p.dy * (target - 1), 0, 1)
      ..scaleByDouble(target, target, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(context).pop();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        key: const ValueKey('fullscreen_stream_scaffold'),
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTapDown: (d) => _lastTap = d.localPosition,
              onDoubleTap: _toggleZoom,
              child: InteractiveViewer(
                key: const ValueKey('stream_interactive_zoom'),
                transformationController: _zoom,
                minScale: 1,
                maxScale: 8,
                child: SizedBox.expand(child: Builder(builder: widget.video)),
              ),
            ),
            if (_hint)
              Positioned(
                left: 0,
                right: 0,
                bottom: 24,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(16)),
                      child: Text(
                        tx(
                          en: 'Pinch or mouse wheel to zoom · double tap · Esc exits',
                          pt: 'Pinça ou roda do mouse para ampliar · toque duplo · Esc sai',
                          es: 'Pellizca o rueda del ratón para ampliar · doble toque · Esc sale',
                        ),
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              top: 8,
              right: 8,
              child: SafeArea(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.controls case final controls?)
                      Material(key: const ValueKey('stream_controls'), color: Colors.black54, borderRadius: BorderRadius.circular(24), child: controls),
                    const SizedBox(width: 8),
                    if (_isMobile)
                      Material(
                        color: Colors.black54,
                        shape: const CircleBorder(),
                        child: IconButton(
                          key: const ValueKey('stream_rotate_button'),
                          tooltip: tx(en: 'Rotate screen', pt: 'Girar a tela', es: 'Girar la pantalla'),
                          icon: const Icon(Icons.rotate_right_rounded, color: Colors.white),
                          onPressed: _rotate,
                        ),
                      ),
                    const SizedBox(width: 8),
                    Material(
                      color: Colors.black54,
                      shape: const CircleBorder(),
                      child: IconButton(
                        key: const ValueKey('stream_exit_button'),
                        tooltip: tx(en: 'Exit full screen', pt: 'Sair da tela cheia', es: 'Salir de pantalla completa'),
                        icon: const Icon(Icons.fullscreen_exit_rounded, color: Colors.white),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 12,
              left: 12,
              child: SafeArea(
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                    child: Text(widget.title, style: const TextStyle(color: Colors.white, fontSize: 13)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
