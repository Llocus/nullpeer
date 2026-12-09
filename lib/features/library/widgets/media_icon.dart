import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../models/library_item.dart';

(IconData, Color) mediaStyle(MediaKind kind) => switch (kind) {
  MediaKind.image => (Icons.image_rounded, Colors.greenAccent),
  MediaKind.video => (Icons.movie_rounded, const Color(0xFF00E5FF)),
  MediaKind.audio => (Icons.headphones_rounded, Colors.cyan),
  MediaKind.document => (Icons.description_rounded, const Color(0xFF4C8DF6)),
  MediaKind.other => (Icons.insert_drive_file_rounded, Colors.grey),
};

String mediaKindLabel(MediaKind kind, {bool plural = true}) => switch (kind) {
  MediaKind.image => plural ? tx(en: 'Images', pt: 'Imagens', es: 'Imágenes') : tx(en: 'Image', pt: 'Imagem', es: 'Imagen'),
  MediaKind.video => plural ? tx(en: 'Videos', pt: 'Vídeos', es: 'Vídeos') : tx(en: 'Video', pt: 'Vídeo', es: 'Vídeo'),
  MediaKind.audio => plural ? tx(en: 'Audio', pt: 'Áudios', es: 'Audios') : tx(en: 'Audio', pt: 'Áudio', es: 'Audio'),
  MediaKind.document => plural ? tx(en: 'Documents', pt: 'Documentos', es: 'Documentos') : tx(en: 'Document', pt: 'Documento', es: 'Documento'),
  MediaKind.other => plural ? tx(en: 'Other', pt: 'Outros', es: 'Otros') : tx(en: 'Other', pt: 'Outro', es: 'Otro'),
};

class MediaIcon extends StatelessWidget {
  const MediaIcon({super.key, required this.kind, this.size = 40});

  final MediaKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = mediaStyle(kind);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
      child: Icon(icon, color: color, size: size * 0.55),
    );
  }
}
