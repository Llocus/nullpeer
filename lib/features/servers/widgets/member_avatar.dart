import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../home/widgets/server_rail.dart';

class MemberAvatar extends StatelessWidget {
  const MemberAvatar({super.key, required this.userId, required this.name, this.size = 36, this.online, this.photo, this.speaking = false});

  static const speakingColor = Color(0xFF23A55A);

  final String userId;
  final String name;
  final double size;
  final bool? online;
  final Uint8List? photo;
  final bool speaking;

  @override
  Widget build(BuildContext context) {
    final image = photo;
    final face = image != null
        ? ClipOval(
            child: Image.memory(image, width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: (size * 2).round()),
          )
        : CircleAvatar(
            radius: size / 2,
            backgroundColor: AppColors.forId(userId),
            child: Text(
              initialsOf(name.replaceAll('#', '')),
              style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700, fontSize: size * 0.38),
            ),
          );
    final ring = (size * 0.08).clamp(2.0, 4.0);
    final avatar = AnimatedContainer(
      key: ValueKey('member_avatar_${speaking ? 'speaking' : 'quiet'}'),
      duration: const Duration(milliseconds: 120),
      width: size,
      height: size,
      foregroundDecoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: speaking ? speakingColor : Colors.transparent, width: ring),
      ),
      child: face,
    );
    if (online == null) return avatar;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatar,
        Positioned(
          right: -1,
          bottom: -1,
          child: Container(
            width: size * 0.32,
            height: size * 0.32,
            decoration: BoxDecoration(
              color: online! ? const Color(0xFF3BA55D) : const Color(0xFF747F8D),
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.sidePanel, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}
