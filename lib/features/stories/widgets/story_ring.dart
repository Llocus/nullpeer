import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../providers/story_providers.dart';
import 'story_viewer.dart';

class StoryRing extends ConsumerWidget {
  const StoryRing({super.key, required this.userId, required this.child});

  final String? userId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = userId;
    if (user == null) return child;
    final status = ref.watch(storyControllerProvider.select((state) => state.others.containsKey(user) ? (state.unseen(user) ? 2 : 1) : 0));
    if (status == 0) return child;
    final unseen = status == 2;
    return Semantics(
      button: true,
      label: unseen ? tx(en: 'New story', pt: 'Story novo', es: 'Historia nueva') : tx(en: 'Story', pt: 'Story', es: 'Historia'),
      child: GestureDetector(
        key: ValueKey('story_ring_$user'),
        behavior: HitTestBehavior.opaque,
        onTap: () => showStoryViewer(context, authors: [user], start: user),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -3.5,
              top: -3.5,
              right: -3.5,
              bottom: -3.5,
              child: IgnorePointer(
                child: CustomPaint(
                  key: ValueKey(unseen ? 'story_ring_unseen' : 'story_ring_seen'),
                  painter: _RingPainter(
                    unseen ? [AppColors.neonCyan, AppColors.cyanSecondary, AppColors.neonCyan] : [AppColors.ink(0.28), AppColors.ink(0.28)],
                    unseen ? 2.2 : 1.4,
                  ),
                ),
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.colors, this.width);

  final List<Color> colors;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..shader = SweepGradient(colors: colors).createShader(rect);
    canvas.drawCircle(rect.center, (size.shortestSide - width) / 2, paint);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.width != width || old.colors != colors;
}
