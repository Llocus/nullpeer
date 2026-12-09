import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pasteboard/pasteboard.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';

Future<bool> copyImageToClipboard(Uint8List bytes) async {
  try {
    if (!kIsWeb && Platform.isLinux) {
      final wl = await Process.start('wl-copy', ['--type', 'image/png']);
      wl.stdin.add(bytes);
      await wl.stdin.close();
      if (await wl.exitCode == 0) return true;

      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/copy_${DateTime.now().microsecondsSinceEpoch}.png');
      await f.writeAsBytes(bytes, flush: true);
      try {
        final x = await Process.run('xclip', ['-selection', 'clipboard', '-t', 'image/png', '-i', f.path]);
        return x.exitCode == 0;
      } finally {
        await f.delete();
      }
    }
    await Pasteboard.writeImage(bytes);
    return true;
  } catch (e) {
    if (kDebugMode) print('Copy image: $e');
    return false;
  }
}

class CopyImage extends StatelessWidget {
  final Widget child;
  final Future<Uint8List?> Function() bytes;

  const CopyImage({super.key, required this.child, required this.bytes});

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final data = await bytes();
    final ok = data != null && await copyImageToClipboard(data);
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

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onSecondaryTapUp: (d) async {
        final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
        final choice = await showMenu<String>(
          context: context,
          position: RelativeRect.fromRect(d.globalPosition & const Size(1, 1), Offset.zero & overlay.size),
          color: AppColors.surfaceElevated,
          items: [
            PopupMenuItem<String>(
              value: 'copy',
              child: Row(
                children: [
                  const Icon(Icons.copy_rounded, size: 18, color: AppColors.neonCyan),
                  const SizedBox(width: 10),
                  Text(
                    tx(en: 'Copy image', pt: 'Copiar imagem', es: 'Copiar imagen'),
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
          ],
        );
        if (choice == 'copy' && context.mounted) await _copy(context);
      },
      child: child,
    );
  }
}
