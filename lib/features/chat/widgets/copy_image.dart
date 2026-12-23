import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:pasteboard/pasteboard.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/platform/desktop_window.dart';
import '../../../core/theme.dart';

typedef ImageLoader = Future<Uint8List?> Function();

bool get canCopyImages => switch (defaultTargetPlatform) {
  TargetPlatform.linux || TargetPlatform.windows || TargetPlatform.macOS => true,
  _ => false,
};

Future<Uint8List?> imageAsPng(Uint8List bytes) async {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (bytes.length > signature.length && listEquals(bytes.sublist(0, signature.length), signature)) return bytes;
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.png))?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

Future<bool> copyImageToClipboard(Uint8List bytes) async {
  try {
    final png = await imageAsPng(bytes);
    if (png == null) return false;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) return await DesktopWindow.copyImage(png);
    await Pasteboard.writeImage(png);
    return true;
  } on Object {
    return false;
  }
}

Future<void> copyImage(BuildContext context, ImageLoader load) async {
  final messenger = ScaffoldMessenger.of(context);
  Uint8List? data;
  try {
    data = await load();
  } on Object {
    data = null;
  }
  final ok = data != null && await copyImageToClipboard(data);
  if (!messenger.mounted) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        ok
            ? tx(en: 'Image copied!', pt: 'Imagem copiada!', es: '¡Imagen copiada!')
            : tx(en: 'Could not copy the image.', pt: 'Não consegui copiar a imagem.', es: 'No pude copiar la imagen.'),
      ),
      backgroundColor: AppColors.surface,
      duration: const Duration(seconds: 2),
    ),
  );
}

class PressedImage {
  int? _pointer;
  ImageLoader? _load;

  void press(int pointer, ImageLoader load) {
    _pointer = pointer;
    _load = load;
  }

  void settle(int pointer) {
    if (_pointer != pointer) _load = null;
  }

  ImageLoader? get current => _load;
}

class CopyImageHost extends InheritedWidget {
  const CopyImageHost({super.key, required this.pressed, required super.child});

  final PressedImage pressed;

  static PressedImage? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<CopyImageHost>()?.pressed;

  @override
  bool updateShouldNotify(CopyImageHost oldWidget) => pressed != oldWidget.pressed;
}

class CopyImage extends StatelessWidget {
  const CopyImage({super.key, required this.child, required this.bytes});

  final Widget child;
  final ImageLoader bytes;

  Future<void> _menu(BuildContext context, Offset position) async {
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(position & const Size(1, 1), Offset.zero & overlay.size),
      color: AppColors.surface,
      items: [
        PopupMenuItem<String>(
          value: 'copy',
          height: 38,
          child: Row(
            children: [
              Icon(Icons.content_copy_rounded, size: 18, color: AppColors.ink(0.7)),
              const SizedBox(width: 12),
              Text(
                tx(en: 'Copy', pt: 'Copiar', es: 'Copiar'),
                style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
    if (choice == 'copy' && context.mounted) await copyImage(context, bytes);
  }

  @override
  Widget build(BuildContext context) {
    if (!canCopyImages) return child;
    final host = CopyImageHost.maybeOf(context);
    if (host == null) return GestureDetector(onSecondaryTapUp: (details) => _menu(context, details.globalPosition), child: child);
    return Listener(
      onPointerDown: (event) {
        if (event.buttons == kSecondaryMouseButton) host.press(event.pointer, bytes);
      },
      child: child,
    );
  }
}
