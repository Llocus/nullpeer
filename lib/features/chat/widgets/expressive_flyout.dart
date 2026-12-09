import 'package:flutter/material.dart';

import '../services/gif_service.dart';
import 'expressive_panel.dart';

class ExpressiveFlyout extends StatefulWidget {
  const ExpressiveFlyout({
    super.key,
    required this.open,
    required this.onDismiss,
    required this.onEmoji,
    required this.child,
    this.onBackspace,
    this.onGif,
    this.onSticker,
  });

  static const width = 450.0;
  static const height = 400.0;

  final bool open;
  final VoidCallback onDismiss;
  final ValueChanged<String> onEmoji;
  final VoidCallback? onBackspace;
  final ValueChanged<GifResult>? onGif;
  final ValueChanged<StickerPick>? onSticker;
  final Widget child;

  @override
  State<ExpressiveFlyout> createState() => _ExpressiveFlyoutState();
}

class _ExpressiveFlyoutState extends State<ExpressiveFlyout> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();

  @override
  void initState() {
    super.initState();
    if (widget.open) _scheduleSync();
  }

  @override
  void didUpdateWidget(ExpressiveFlyout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open != widget.open) _scheduleSync();
  }

  void _scheduleSync() => WidgetsBinding.instance.addPostFrameCallback((_) => _sync());

  void _sync() {
    if (!mounted) return;
    if (widget.open && !_portal.isShowing) {
      _portal.show();
    } else if (!widget.open && _portal.isShowing) {
      _portal.hide();
    }
  }

  Widget _popup(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: GestureDetector(key: const ValueKey('expressive_flyout_barrier'), behavior: HitTestBehavior.translucent, onTap: widget.onDismiss),
      ),
      CompositedTransformFollower(
        link: _link,
        showWhenUnlinked: false,
        targetAnchor: Alignment.topRight,
        followerAnchor: Alignment.bottomRight,
        offset: const Offset(0, -12),
        child: Align(
          alignment: Alignment.bottomRight,
          widthFactor: 1,
          heightFactor: 1,
          child: Material(
            key: const ValueKey('expressive_flyout'),
            elevation: 16,
            color: const Color(0xFF0D1B2A),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFF1E3A5F), width: 1.2),
            ),
            child: SizedBox(
              width: ExpressiveFlyout.width,
              height: ExpressiveFlyout.height,
              child: ExpressivePanel(
                height: ExpressiveFlyout.height,
                onEmoji: widget.onEmoji,
                onBackspace: widget.onBackspace,
                onGif: widget.onGif,
                onSticker: widget.onSticker,
              ),
            ),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => CompositedTransformTarget(
    link: _link,
    child: OverlayPortal(controller: _portal, overlayChildBuilder: _popup, child: widget.child),
  );
}
