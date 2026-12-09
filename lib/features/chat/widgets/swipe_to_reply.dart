import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme.dart';

class SwipeToReply extends StatefulWidget {
  const SwipeToReply({super.key, required this.onReply, required this.child});

  final VoidCallback? onReply;
  final Widget child;

  static const threshold = 64.0;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply> {
  double _offset = 0;
  bool _dragging = false;

  void _reset() => setState(() {
    _dragging = false;
    _offset = 0;
  });

  @override
  Widget build(BuildContext context) {
    final onReply = widget.onReply;
    if (onReply == null) return widget.child;
    final progress = (_offset / SwipeToReply.threshold).clamp(0.0, 1.0);
    final ready = _offset >= SwipeToReply.threshold;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (details) {
        final next = (_offset + details.delta.dx).clamp(0.0, SwipeToReply.threshold * 1.5);
        if (next >= SwipeToReply.threshold && _offset < SwipeToReply.threshold) HapticFeedback.mediumImpact();
        setState(() {
          _dragging = true;
          _offset = next;
        });
      },
      onHorizontalDragEnd: (_) {
        if (_offset >= SwipeToReply.threshold) onReply();
        _reset();
      },
      onHorizontalDragCancel: _reset,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (_offset > 4)
            Positioned(
              left: 10,
              top: 0,
              bottom: 0,
              child: Center(
                child: Opacity(
                  opacity: progress,
                  child: Transform.scale(
                    scale: 0.4 + 0.6 * progress,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: ready ? AppColors.neonCyan : AppColors.surfaceElevated, shape: BoxShape.circle),
                      child: Icon(Icons.reply_rounded, size: 20, color: ready ? Colors.black : AppColors.neonCyan),
                    ),
                  ),
                ),
              ),
            ),
          TweenAnimationBuilder<double>(
            tween: Tween(end: _offset),
            duration: _dragging ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, offset, child) => Transform.translate(offset: Offset(offset, 0), child: child),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}
