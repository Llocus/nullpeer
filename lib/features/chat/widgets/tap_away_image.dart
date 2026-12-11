import 'dart:typed_data';

import 'package:flutter/material.dart';

class TapAwayImage extends StatelessWidget {
  const TapAwayImage({super.key, required this.bytes, required this.onDismiss});

  final Uint8List bytes;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: const ValueKey('image_viewer_backdrop'),
    behavior: HitTestBehavior.opaque,
    onTap: onDismiss,
    child: InteractiveViewer(
      maxScale: 6,
      child: Center(
        child: GestureDetector(
          key: const ValueKey('image_viewer_image'),
          onTap: () {},
          child: Image.memory(bytes, fit: BoxFit.contain),
        ),
      ),
    ),
  );
}
