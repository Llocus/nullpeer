import 'dart:ui';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/api_client.dart';
import '../../../core/files/file_export.dart';
import '../../../core/files/file_io_stream.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../models/attachment.dart';
import '../providers/chat_providers.dart';
import '../services/media_service.dart';
import '../services/gallery_source.dart';
import '../services/video_probe.dart';
import '../../media/widgets/document_viewer_dialog.dart';
import 'copy_image.dart';
import 'camera_capture_dialog.dart';
import 'media_gallery.dart';
import 'media_player_card.dart';
import 'voice_note.dart';

enum AttachmentSource { document, gallery, camera, contact, location, poll, activity, viewOnce }

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String mediaError(Object error) => switch (error) {
  ApiException(errorCode: final code) => txError(code),
  MediaException(code: 'ERR_FILE_TOO_LARGE') => tx(
    en: 'The file is too large: up to 512 MB for audio and video, 64 MB for other files.',
    pt: 'O arquivo é grande demais: até 512 MB para áudio e vídeo, 64 MB para os demais.',
    es: 'El archivo es demasiado grande: hasta 512 MB para audio y video, 64 MB para los demás.',
  ),
  MediaException(code: 'ERR_MEDIA_UNAVAILABLE') => tx(
    en: 'Available when the sender is online.',
    pt: 'Disponível quando quem enviou estiver online.',
    es: 'Disponible cuando quien lo envió esté en línea.',
  ),
  MediaException(code: 'ERR_MEDIA_CANCELLED') => tx(en: 'Download cancelled.', pt: 'Download cancelado.', es: 'Descarga cancelada.'),
  MediaException() => tx(
    en: 'The file failed the integrity check and was discarded.',
    pt: 'O arquivo falhou na verificação de integridade e foi descartado.',
    es: 'El archivo no pasó la verificación de integridad y se descartó.',
  ),
  _ => txError('ERR_UNKNOWN'),
};

class BlobHolders extends InheritedWidget {
  const BlobHolders({super.key, required this.ids, required super.child});

  final List<String> ids;

  static List<String> of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<BlobHolders>()?.ids ?? const [];

  @override
  bool updateShouldNotify(BlobHolders oldWidget) => oldWidget.ids.join('|') != ids.join('|');
}

bool get cameraAvailable => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

Future<AttachmentSource?> showAttachmentMenu(
  BuildContext context,
  GlobalKey anchor, {
  bool viewOnce = false,
  bool allowViewOnce = true,
  bool allowActivity = false,
}) {
  final box = anchor.currentContext?.findRenderObject() as RenderBox?;
  final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
  final opened = MediaQuery.of(context);
  final above = opened.size.height - opened.viewInsets.bottom - origin.dy;
  return showGeneralDialog<AttachmentSource>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (dialogContext, _, _) {
      final screen = MediaQuery.sizeOf(dialogContext);
      final keyboard = MediaQuery.viewInsetsOf(dialogContext).bottom;
      Widget item(AttachmentSource source, IconData icon, Color color, String label) => InkWell(
        key: ValueKey('attach_${source.name}'),
        onTap: () => Navigator.pop(dialogContext, source),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 14),
              Flexible(
                child: Text(
                  label,
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0.2),
                ),
              ),
            ],
          ),
        ),
      );
      return Stack(
        children: [
          Positioned(
            left: origin.dx.clamp(8, screen.width - 218),
            bottom: (above + keyboard + 8).clamp(8, screen.height - 8),
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: 210,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white12),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 20, offset: Offset(0, 8))],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!viewOnce)
                      item(AttachmentSource.document, Icons.description_rounded, const Color(0xFF9D65FF), tx(en: 'Document', pt: 'Documento', es: 'Documento')),
                    item(AttachmentSource.gallery, Icons.photo_library_rounded, const Color(0xFF2196F3), tx(en: 'Photos', pt: 'Fotos', es: 'Fotos')),
                    if (cameraAvailable)
                      item(AttachmentSource.camera, Icons.camera_alt_rounded, const Color(0xFFFF2A6D), tx(en: 'Camera', pt: 'Câmera', es: 'Cámara')),
                    if (!viewOnce) ...[
                      item(AttachmentSource.contact, Icons.person_rounded, AppColors.neonCyan, tx(en: 'Contact', pt: 'Contato', es: 'Contacto')),
                      item(
                        AttachmentSource.location,
                        Icons.location_on_rounded,
                        const Color(0xFF00E676),
                        tx(en: 'Location', pt: 'Localização', es: 'Ubicación'),
                      ),
                      item(AttachmentSource.poll, Icons.poll_rounded, const Color(0xFFFFB300), tx(en: 'Poll', pt: 'Enquete', es: 'Encuesta')),
                      if (allowActivity)
                        item(
                          AttachmentSource.activity,
                          Icons.sports_esports_rounded,
                          const Color(0xFF7C4DFF),
                          tx(en: 'Activity', pt: 'Atividade', es: 'Actividad'),
                        ),
                    ],
                    if (allowViewOnce)
                      item(
                        AttachmentSource.viewOnce,
                        Icons.looks_one_rounded,
                        AppColors.neonCyan,
                        viewOnce
                            ? tx(en: 'Cancel one-time view', pt: 'Cancelar visualização única', es: 'Cancelar visualización única')
                            : tx(en: 'One-time view', pt: 'Visualização única', es: 'Visualización única'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

Future<List<PreparedFile>> pickAttachments(BuildContext context, AttachmentSource source) async {
  final files = await _pickFiles(context, source);
  final prepared = <PreparedFile>[];
  for (final file in files.take(10)) {
    if (await file.length() > Attachment.limitFor(PreparedFile.mimeOf(file.name))) throw const MediaException('ERR_FILE_TOO_LARGE');
    final candidate = source == AttachmentSource.document && file.path.isNotEmpty && supportsDiskStreaming
        ? await PreparedFile.preparePath(file.path, file.name)
        : await PreparedFile.prepare(await file.readAsBytes(), file.name, asImage: source != AttachmentSource.document);
    final details = candidate.isVideo ? await const VideoProbe().probe(file.path) : null;
    prepared.add(details == null ? candidate : candidate.withVideo(details));
  }
  return prepared;
}

Future<List<XFile>> _pickFiles(BuildContext context, AttachmentSource source) => switch (source) {
  AttachmentSource.viewOnce ||
  AttachmentSource.contact ||
  AttachmentSource.location ||
  AttachmentSource.poll ||
  AttachmentSource.activity => Future.value(const <XFile>[]),
  AttachmentSource.document => openFiles(),
  AttachmentSource.gallery => _pickGallery(context),
  AttachmentSource.camera => kIsWeb ? ImagePicker().pickImage(source: ImageSource.camera).then((file) => [?file]) : _capture(context),
};

Future<List<XFile>> _capture(BuildContext context) async {
  final result = await CameraCaptureDialog.show(context);
  if (result == null) return const [];
  final file = result.file;
  if (file != null) return [XFile(file.path, name: result.fileName)];
  final bytes = result.bytes;
  return bytes == null ? const [] : [XFile.fromData(bytes, name: result.fileName)];
}

const _photosAndVideos = XTypeGroup(
  label: 'Photos and videos',
  extensions: ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'heif', 'mp4', 'mov', 'm4v', 'webm', 'mkv', 'avi', '3gp'],
  mimeTypes: ['image/*', 'video/*'],
  uniformTypeIdentifiers: ['public.image', 'public.movie'],
);

Future<List<XFile>> _pickGallery(BuildContext context) async {
  final source = SystemGallerySource();
  if (!source.available) return openFiles(acceptedTypeGroups: const [_photosAndVideos]);
  if (await source.requestAccess() == GalleryAccess.denied || !context.mounted) return ImagePicker().pickMultipleMedia(limit: 10);
  final result = await MediaGallery.open(context, source: source);
  if (result == null) return const [];
  if (result.openSystemPicker) return ImagePicker().pickMultipleMedia(limit: 10);
  return result.files.map((f) => XFile(f.path)).toList();
}

Future<void> saveAttachment(BuildContext context, WidgetRef ref, Attachment attachment, {List<String>? holders}) async {
  final messenger = ScaffoldMessenger.of(context);
  final sources = holders ?? BlobHolders.of(context);
  try {
    final media = ref.read(mediaServiceProvider);
    final String path;
    if (supportsDiskStreaming && attachment.streamed) {
      final destPath = await prepareDownloadPath(attachment.name);
      await media.saveToFile(attachment, destPath, holders: sources);
      path = destPath;
    } else {
      final bytes = await media.download(attachment, holders: sources);
      path = await saveFile(attachment.name, bytes);
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(tx(en: 'Saved to $path', pt: 'Salvo em $path', es: 'Guardado en $path')),
        action: canOpenMediaFolder ? SnackBarAction(label: openFolderLabel(), onPressed: () => openMediaFolder()) : null,
      ),
    );
  } on Exception catch (error) {
    messenger.showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
  }
}

String openFolderLabel() => tx(en: 'Open folder', pt: 'Abrir pasta', es: 'Abrir carpeta');

class OpenMediaFolderButton extends StatelessWidget {
  const OpenMediaFolderButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (!canOpenMediaFolder) return const SizedBox.shrink();
    return IconButton(
      key: const ValueKey('open_media_folder'),
      tooltip: openFolderLabel(),
      icon: const Icon(Icons.folder_open_rounded, color: AppColors.textMuted),
      onPressed: () async {
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (await openMediaFolder()) return;
        messenger?.showSnackBar(
          SnackBar(
            content: Text(tx(en: 'Could not open the folder', pt: 'Não foi possível abrir a pasta', es: 'No se pudo abrir la carpeta')),
          ),
        );
      },
    );
  }
}

class AttachmentView extends StatelessWidget {
  const AttachmentView({super.key, required this.attachment, required this.mine, this.manualDownload = false});

  final Attachment attachment;
  final bool mine;
  final bool manualDownload;

  @override
  Widget build(BuildContext context) => switch (attachment.kind) {
    AttachmentKind.image when manualDownload => _ManualImage(attachment: attachment),
    AttachmentKind.image => _ImageAttachment(attachment: attachment),
    AttachmentKind.audio => VoiceNote(attachment: attachment, mine: mine),
    AttachmentKind.file when playableInChat(attachment) => MediaPlayerCard(attachment: attachment, mine: mine),
    AttachmentKind.file => _DocumentCard(attachment: attachment, mine: mine),
  };
}

class _ImageAttachment extends ConsumerWidget {
  const _ImageAttachment({required this.attachment});

  final Attachment attachment;

  static const width = 250.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(attachmentBytesProvider(BlobRequest(attachment, BlobHolders.of(context))));
    final ratio = attachment.width > 0 && attachment.height > 0 ? attachment.height / attachment.width : 1.0;
    final height = (width * ratio).clamp(120.0, 340.0);
    final preview = attachment.previewBytes;
    final Widget image = switch (bytes) {
      AsyncData(:final value) => Image.memory(
        value,
        key: const ValueKey('full'),
        width: width,
        height: height,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: 500,
      ),
      AsyncError(:final error) => SizedBox(
        width: width,
        height: height,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.broken_image_rounded, color: Colors.white38, size: 40),
                const SizedBox(height: 6),
                Text(
                  mediaError(error),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
      _ => Stack(
        alignment: Alignment.center,
        children: [
          if (preview != null) Image.memory(preview, width: width, height: height, fit: BoxFit.cover, filterQuality: FilterQuality.medium),
          const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.neonCyan)),
        ],
      ),
    };
    return Container(
      key: ValueKey('attachment_${attachment.blobId}'),
      width: width + 8,
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.1), width: 0.5),
      ),
      padding: const EdgeInsets.all(4),
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: CopyImage(bytes: () async => bytes.hasValue ? bytes.value : null, child: image),
          ),
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                mouseCursor: SystemMouseCursors.click,
                onTap: bytes.hasValue ? () => showImageViewer(context, attachment, bytes.value!) : null,
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
              child: IconButton(
                tooltip: tx(en: 'Save', pt: 'Salvar', es: 'Guardar'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.download_rounded, color: Colors.white, size: 18),
                onPressed: () => saveAttachment(context, ref, attachment),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ManualImage extends ConsumerStatefulWidget {
  const _ManualImage({required this.attachment});

  final Attachment attachment;

  @override
  ConsumerState<_ManualImage> createState() => _ManualImageState();
}

class _ManualImageState extends ConsumerState<_ManualImage> {
  bool _requested = false;

  @override
  Widget build(BuildContext context) {
    final attachment = widget.attachment;
    final local = ref.watch(localAttachmentProvider(attachment));
    if (_requested || local.value != null) return _ImageAttachment(attachment: attachment);
    final ratio = attachment.width > 0 && attachment.height > 0 ? attachment.height / attachment.width : 1.0;
    final height = (_ImageAttachment.width * ratio).clamp(120.0, 340.0);
    final preview = attachment.previewBytes;
    final label = tx(
      en: 'Download ${formatBytes(attachment.size)}',
      pt: 'Baixar ${formatBytes(attachment.size)}',
      es: 'Descargar ${formatBytes(attachment.size)}',
    );
    return Container(
      key: ValueKey('manual_attachment_${attachment.blobId}'),
      width: _ImageAttachment.width + 8,
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.1), width: 0.5),
      ),
      padding: const EdgeInsets.all(4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: _ImageAttachment.width,
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (preview != null)
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                  child: Image.memory(preview, fit: BoxFit.cover, filterQuality: FilterQuality.medium),
                )
              else
                const ColoredBox(color: Color(0xFF111111)),
              Center(
                child: local.isLoading
                    ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.neonCyan))
                    : FilledButton.icon(
                        key: ValueKey('download_attachment_${attachment.blobId}'),
                        style: FilledButton.styleFrom(backgroundColor: Colors.black87, foregroundColor: Colors.white),
                        onPressed: () => setState(() => _requested = true),
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: Text(label),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocumentCard extends ConsumerStatefulWidget {
  const _DocumentCard({required this.attachment, required this.mine});

  final Attachment attachment;
  final bool mine;

  @override
  ConsumerState<_DocumentCard> createState() => _DocumentCardState();
}

class _DocumentCardState extends ConsumerState<_DocumentCard> {
  bool _busy = false;

  (IconData, Color) get _style {
    final name = widget.attachment.name.toLowerCase();
    final mime = widget.attachment.mime;
    if (mime.startsWith('image/')) return (Icons.image, Colors.green);
    if (mime.startsWith('video/')) return (Icons.video_collection, AppColors.neonCyan);
    if (mime.startsWith('audio/')) return (Icons.headphones, Colors.cyan);
    if (name.endsWith('.pdf')) return (Icons.picture_as_pdf_rounded, const Color(0xFFE5484D));
    if (name.endsWith('.doc') || name.endsWith('.docx')) return (Icons.description_rounded, const Color(0xFF4C8DF6));
    if (name.endsWith('.zip') || name.endsWith('.rar') || name.endsWith('.7z')) return (Icons.folder_zip_rounded, Colors.amber);
    return (Icons.insert_drive_file, Colors.grey);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await saveAttachment(context, ref, widget.attachment);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _open() async {
    setState(() => _busy = true);
    try {
      final media = ref.read(mediaServiceProvider);
      final sources = BlobHolders.of(context);
      final bytes = await media.download(widget.attachment, holders: sources);
      final path = await saveFile(widget.attachment.name, bytes);
      if (mounted) {
        await openDocumentInApp(context, path: path, name: widget.attachment.name);
      }
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final (icon, color) = _style;
    return InkWell(
      key: ValueKey('attachment_${widget.attachment.blobId}'),
      onTap: _open,
      child: Container(
        width: 290,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: widget.mine ? const Color(0xFF0D3B43) : AppColors.bubbleFriend, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.attachment.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                  Text(formatBytes(widget.attachment.size), style: const TextStyle(color: Colors.grey, fontSize: 11)),
                ],
              ),
            ),
            _busy
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.neonCyan)),
                  )
                : IconButton(
                    key: ValueKey('attachment_save_${widget.attachment.blobId}'),
                    tooltip: tx(en: 'Download', pt: 'Baixar', es: 'Descargar'),
                    icon: const Icon(Icons.download_rounded, color: Colors.white70),
                    onPressed: _save,
                  ),
          ],
        ),
      ),
    );
  }
}

Future<void> showImageViewer(BuildContext context, Attachment attachment, Uint8List bytes, {bool allowSave = true}) => showDialog<void>(
  context: context,
  barrierColor: Colors.black.withValues(alpha: 0.92),
  builder: (dialogContext) => Consumer(
    builder: (context, ref, _) => Dialog.fullscreen(
      backgroundColor: Colors.transparent,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              maxScale: 6,
              child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                color: Colors.black45,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        attachment.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (allowSave)
                      IconButton(
                        tooltip: tx(en: 'Save', pt: 'Salvar', es: 'Guardar'),
                        icon: const Icon(Icons.download_rounded, color: Colors.white),
                        onPressed: () => saveAttachment(context, ref, attachment),
                      ),
                    IconButton(
                      key: const ValueKey('image_viewer_close'),
                      tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(dialogContext),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);
