import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../media/services/local_media_http_server.dart';
import '../models/cast_device.dart';
import 'cast_dialog.dart';

class CastButton extends StatelessWidget {
  final File? file;
  final MediaSource? source;
  final String filename;
  final String title;
  final double size;
  final Color? color;
  final Future<List<CastDevice>> Function()? discoverOverride;

  const CastButton({super.key, this.file, this.source, this.filename = '', required this.title, this.size = 20, this.color, this.discoverOverride});

  bool get canCast => !kIsWeb && (file != null || source != null);

  @override
  Widget build(BuildContext context) {
    final activeColor = color ?? AppColors.neonCyan;

    return IconButton(
      key: const ValueKey('cast_tv_button'),
      tooltip: tx(en: 'Cast to TV', pt: 'Transmitir para a TV', es: 'Transmitir a la TV'),
      icon: Icon(Icons.tv_rounded, size: size, color: canCast ? activeColor : activeColor.withValues(alpha: 0.4)),
      onPressed: () {
        if (kIsWeb) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              key: const ValueKey('cast_web_unsupported'),
              content: Text(
                tx(
                  en: 'TV casting requires desktop or mobile app.',
                  pt: 'A transmissão para TV requer o app no computador ou celular.',
                  es: 'La transmisión a TV requiere la aplicación de escritorio o móvil.',
                ),
              ),
            ),
          );
          return;
        }

        if (!canCast) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              key: const ValueKey('cast_media_unavailable'),
              content: Text(
                tx(
                  en: 'This media cannot be cast right now.',
                  pt: 'Esta mídia não pode ser transmitida agora.',
                  es: 'Este medio no se puede transmitir ahora.',
                ),
              ),
            ),
          );
          return;
        }

        showCastDialog(context, file: file, source: source, filename: filename, title: title, discoverOverride: discoverOverride);
      },
    );
  }
}
