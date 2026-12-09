import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../features/chat/models/presence.dart';
import '../accessibility/accessibility_service.dart';
import '../theme.dart';

class AppAvatar extends StatelessWidget {
  const AppAvatar({
    super.key,
    this.photo,
    this.name = '',
    this.radius = 18,
    this.presence,
    this.statusBorderColor = AppColors.sidePanel,
    this.backgroundColor = AppColors.cyanSecondary,
    this.badge,
  });

  final Uint8List? photo;
  final String name;
  final double radius;
  final PresenceStatus? presence;
  final Color statusBorderColor;
  final Color backgroundColor;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final size = radius * 2;
    final bytes = photo;
    final core = bytes == null
        ? _fallback(size)
        : ClipOval(
            child: Image.memory(
              bytes,
              width: size,
              height: size,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.high,
              gaplessPlayback: true,
              cacheWidth: (size * (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1) * 2).ceil(),
              errorBuilder: (_, _, _) => _fallback(size),
            ),
          );
    final status = presence;
    if (status == null && badge == null) return core;
    final dot = (radius * 0.7).clamp(10.0, 14.0);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        core,
        if (badge != null)
          Positioned(right: -2, bottom: -2, child: badge!)
        else if (status != null)
          Positioned(
            right: -1,
            bottom: -1,
            child: StatusDot(status: status, size: dot, borderColor: statusBorderColor),
          ),
      ],
    );
  }

  Widget _fallback(double size) {
    final trimmed = name.replaceAll('@', '').trim();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: backgroundColor, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Text(
        trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase(),
        style: TextStyle(color: Colors.white, fontSize: radius * 0.8, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.status, this.size = 12, this.borderColor = AppColors.sidePanel});

  final PresenceStatus status;
  final double size;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final symbol = AccessibilityService().prefs.doNotRelyOnColor ? status.symbol : null;
    return Semantics(
      label: status.label,
      child: ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: status.color,
            shape: BoxShape.circle,
            border: Border.all(color: borderColor, width: 2),
          ),
          child: symbol == null ? null : Icon(symbol, size: size - 4, color: Colors.black),
        ),
      ),
    );
  }
}
