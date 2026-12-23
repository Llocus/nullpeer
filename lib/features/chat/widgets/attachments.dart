import 'dart:ui';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/api_client.dart';
import '../../../core/files/file_export.dart';
import '../../../core/files/file_io_stream.dart';
import '../../../core/files/phone_gallery.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/audio/media_effects.dart';
import '../../../core/audio/voice_effects.dart';
import '../../../core/theme.dart';
import '../../settings/providers/appearance_provider.dart';
import '../models/attachment.dart';
import '../providers/chat_providers.dart';
import '../services/media_service.dart';
import '../services/gallery_source.dart';
import '../services/video_probe.dart';
import '../../media/widgets/document_viewer_dialog.dart';
import 'conversation_gallery.dart';
import 'copy_image.dart';
import 'fullscreen_media_viewer.dart';
import 'camera_capture_dialog.dart';
import 'media_gallery.dart';
import 'media_player_card.dart';
import 'voice_note.dart';
import 'tap_away_image.dart';

enum AttachmentSource { document, gallery, camera, soundEffect, contact, location, poll, activity, viewOnce, quality }

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

const maxPickedMedia = 30;

String mediaError(Object error) => switch (error) {
  ApiException(errorCode: final code) => txError(code),
  MediaException(code: 'ERR_FILE_TOO_LARGE') => tx(
    en: 'The file is too large to send this way: up to 64 MB for view once and stories, 512 MB in the browser.',
    pt: 'O arquivo é grande demais para este envio: até 64 MB em visualização única e status, 512 MB no navegador.',
    es: 'El archivo es demasiado grande para este envío: hasta 64 MB en ver una vez y estados, 512 MB en el navegador.',
  ),
  MediaException(code: 'ERR_MEDIA_UNAVAILABLE') => tx(
    en: 'Available when the sender is online.',
    pt: 'Disponível quando quem enviou estiver online.',
    es: 'Disponible cuando quien lo envió esté en línea.',
  ),
  MediaException(code: 'ERR_SEND_FAILED') => tx(
    en: 'It could not be sent. Try again.',
    pt: 'Não foi possível enviar. Tente de novo.',
    es: 'No se pudo enviar. Inténtalo de nuevo.',
  ),
  MediaException(code: 'ERR_SEND_INTERRUPTED') => tx(en: 'Sending was interrupted.', pt: 'O envio foi interrompido.', es: 'El envío se interrumpió.'),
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

typedef AttachmentAction = ({AttachmentSource source, IconData icon, Color color, String label});

List<AttachmentAction> attachmentActions({bool viewOnce = false, bool allowViewOnce = true, bool allowActivity = false, bool camera = true, bool? hd}) => [
  if (!viewOnce)
    (
      source: AttachmentSource.document,
      icon: Icons.description_rounded,
      color: const Color(0xFF9D65FF),
      label: tx(en: 'Document', pt: 'Documento', es: 'Documento'),
    ),
  (
    source: AttachmentSource.gallery,
    icon: Icons.photo_library_rounded,
    color: const Color(0xFF2196F3),
    label: tx(en: 'Photos and videos', pt: 'Fotos e vídeos', es: 'Fotos y videos'),
  ),
  if (camera && cameraAvailable)
    (source: AttachmentSource.camera, icon: Icons.camera_alt_rounded, color: const Color(0xFFFF2A6D), label: tx(en: 'Camera', pt: 'Câmera', es: 'Cámara')),
  if (!viewOnce && mediaEffectsKnownAvailable)
    (
      source: AttachmentSource.soundEffect,
      icon: Icons.graphic_eq_rounded,
      color: const Color(0xFFFF4FA3),
      label: tx(en: 'Video or audio with effect', pt: 'Vídeo ou áudio com efeito', es: 'Vídeo o audio con efecto'),
    ),
  if (!viewOnce) ...[
    (source: AttachmentSource.contact, icon: Icons.person_rounded, color: AppColors.neonCyan, label: tx(en: 'Contact', pt: 'Contato', es: 'Contacto')),
    (
      source: AttachmentSource.location,
      icon: Icons.location_on_rounded,
      color: const Color(0xFF00E676),
      label: tx(en: 'Location', pt: 'Localização', es: 'Ubicación'),
    ),
    (source: AttachmentSource.poll, icon: Icons.poll_rounded, color: const Color(0xFFFFB300), label: tx(en: 'Poll', pt: 'Enquete', es: 'Encuesta')),
    if (allowActivity)
      (
        source: AttachmentSource.activity,
        icon: Icons.sports_esports_rounded,
        color: const Color(0xFF7C4DFF),
        label: tx(en: 'Activity', pt: 'Atividade', es: 'Actividad'),
      ),
  ],
  if (hd != null)
    (
      source: AttachmentSource.quality,
      icon: hd ? Icons.hd_rounded : Icons.hd_outlined,
      color: const Color(0xFF00BFA5),
      label: hd
          ? tx(en: 'HD on: no quality loss', pt: 'HD ligado: sem perda de qualidade', es: 'HD activado: sin pérdida de calidad')
          : tx(en: 'Send in HD (no quality loss)', pt: 'Enviar em HD (sem perda)', es: 'Enviar en HD (sin pérdida)'),
    ),
  if (allowViewOnce)
    (
      source: AttachmentSource.viewOnce,
      icon: Icons.looks_one_rounded,
      color: AppColors.neonCyan,
      label: viewOnce
          ? tx(en: 'Cancel one-time view', pt: 'Cancelar visualização única', es: 'Cancelar visualización única')
          : tx(en: 'One-time view', pt: 'Visualização única', es: 'Visualización única'),
    ),
];

Future<AttachmentSource?> showAttachmentMenu(
  BuildContext context,
  GlobalKey anchor, {
  bool viewOnce = false,
  bool allowViewOnce = true,
  bool allowActivity = false,
  bool? hd,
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
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0.2),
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
                  border: Border.all(color: AppColors.ink(0.12)),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 20, offset: Offset(0, 8))],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final action in attachmentActions(viewOnce: viewOnce, allowViewOnce: allowViewOnce, allowActivity: allowActivity, hd: hd))
                      item(action.source, action.icon, action.color, action.label),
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

Future<List<PreparedFile>> pickAttachments(BuildContext context, AttachmentSource source) async =>
    prepareAttachments(await pickAttachmentFiles(context, source), source: source);

Future<List<PreparedFile>> prepareAttachments(List<XFile> files, {AttachmentSource source = AttachmentSource.gallery}) async {
  final prepared = <PreparedFile>[];
  for (final file in files) {
    if (await file.length() > Attachment.limit) throw const MediaException('ERR_FILE_TOO_LARGE');
    final candidate = file.path.isNotEmpty && supportsDiskStreaming
        ? await PreparedFile.preparePath(file.path, file.name, asImage: source != AttachmentSource.document)
        : await PreparedFile.prepare(await file.readAsBytes(), file.name, asImage: source != AttachmentSource.document);
    final details = candidate.isVideo ? await const VideoProbe().probe(file.path) : null;
    prepared.add(details == null ? candidate : candidate.withVideo(details));
  }
  return prepared;
}

Future<List<XFile>> pickAttachmentFiles(BuildContext context, AttachmentSource source) => switch (source) {
  AttachmentSource.viewOnce ||
  AttachmentSource.quality ||
  AttachmentSource.contact ||
  AttachmentSource.location ||
  AttachmentSource.poll ||
  AttachmentSource.activity => Future.value(const <XFile>[]),
  AttachmentSource.document => openFiles(),
  AttachmentSource.gallery => _pickGallery(context),
  AttachmentSource.soundEffect => _pickWithEffect(context),
  AttachmentSource.camera => kIsWeb ? ImagePicker().pickImage(source: ImageSource.camera).then((file) => [?file]) : _capture(context),
};

Future<List<XFile>> _capture(BuildContext context) async {
  final result = await CameraCaptureDialog.show(context);
  if (result == null) return const [];
  final file = result.file;
  if (file != null) {
    PhoneGallery.captured(file.path);
    return [XFile(file.path, name: result.fileName)];
  }
  final bytes = result.bytes;
  return bytes == null ? const [] : [XFile.fromData(bytes, name: result.fileName)];
}

XTypeGroup get _videosAndAudio => XTypeGroup(
  label: tx(en: 'Videos and audio', pt: 'Vídeos e áudios', es: 'Videos y audios'),
  extensions: ['mp4', 'mov', 'm4v', 'webm', 'mkv', 'avi', '3gp', 'mp3', 'wav', 'ogg', 'oga', 'm4a', 'aac', 'flac', 'opus'],
  mimeTypes: ['video/*', 'audio/*'],
  uniformTypeIdentifiers: ['public.movie', 'public.audio'],
);

Future<List<XFile>> _pickWithEffect(BuildContext context) async {
  final file = await openFile(acceptedTypeGroups: [_videosAndAudio]);
  if (file == null || file.path.isEmpty || !context.mounted) return const [];
  final effect = await showVoiceEffectDialog(context);
  if (effect == null || !context.mounted) return const [];
  if (effect == VoiceEffect.none) return [file];
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(minutes: 5),
      content: Text(tx(en: 'Applying ${effect.label}…', pt: 'Aplicando ${effect.label}…', es: 'Aplicando ${effect.label}…')),
    ),
  );
  final output = await renderMediaEffect(file.path, effect);
  messenger.hideCurrentSnackBar();
  if (output == null) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          tx(
            en: 'Could not apply the effect to this file.',
            pt: 'Não foi possível aplicar o efeito neste arquivo.',
            es: 'No se pudo aplicar el efecto a este archivo.',
          ),
        ),
        backgroundColor: AppColors.neonRed,
      ),
    );
    return const [];
  }
  final stem = file.name.contains('.') ? file.name.substring(0, file.name.lastIndexOf('.')) : file.name;
  final extension = output.substring(output.lastIndexOf('.'));
  return [XFile(output, name: '$stem-${effect.name}$extension')];
}

Future<VoiceEffect?> showVoiceEffectDialog(BuildContext context) => showDialog<VoiceEffect>(
  context: context,
  builder: (context) => AlertDialog(
    key: const ValueKey('voice_effect_dialog'),
    backgroundColor: AppColors.dialogBackground,
    title: Text(
      tx(en: 'Sound effect', pt: 'Efeito no som', es: 'Efecto de sonido'),
      style: TextStyle(color: AppColors.textPrimary),
    ),
    content: SizedBox(
      width: 360,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final effect in VoiceEffect.values)
            ActionChip(
              key: ValueKey('voice_effect_choice_${effect.name}'),
              avatar: Icon(effect.icon, size: 18, color: AppColors.neonCyan),
              label: Text(effect.label),
              onPressed: () => Navigator.pop(context, effect),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
      ),
    ],
  ),
);

XTypeGroup get _photosAndVideos => XTypeGroup(
  label: tx(en: 'Photos and videos', pt: 'Fotos e vídeos', es: 'Fotos y videos'),
  extensions: ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'heif', 'mp4', 'mov', 'm4v', 'webm', 'mkv', 'avi', '3gp'],
  mimeTypes: ['image/*', 'video/*'],
  uniformTypeIdentifiers: ['public.image', 'public.movie'],
);

Future<List<XFile>> _pickGallery(BuildContext context) async {
  final source = SystemGallerySource();
  if (!source.available) return openFiles(acceptedTypeGroups: [_photosAndVideos]);
  if (await source.requestAccess() == GalleryAccess.denied || !context.mounted) return ImagePicker().pickMultipleMedia(limit: maxPickedMedia);
  final result = await MediaGallery.open(context, source: source, maxSelected: maxPickedMedia);
  if (result == null) return const [];
  if (result.openSystemPicker) return ImagePicker().pickMultipleMedia(limit: maxPickedMedia);
  return result.files.map((f) => XFile(f.path)).toList();
}

Future<String> _writeAttachment(MediaService media, Attachment attachment, List<String> holders) async {
  if (!supportsDiskStreaming || !attachment.streamed) return saveFile(attachment.name, await media.download(attachment, holders: holders));
  final path = await prepareDownloadPath(attachment.name);
  await media.saveToFile(attachment, path, holders: holders);
  return path;
}

Future<void> saveAttachment(BuildContext context, WidgetRef ref, Attachment attachment, {List<String>? holders}) async {
  final messenger = ScaffoldMessenger.of(context);
  final sources = holders ?? BlobHolders.of(context);
  try {
    final path = await _writeAttachment(ref.read(mediaServiceProvider), attachment, sources);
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
      icon: Icon(Icons.folder_open_rounded, color: AppColors.textMuted),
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

  static const baseWidth = 250.0;

  static double widthFor(BuildContext context, double scale) => (baseWidth * scale).clamp(140.0, MediaQuery.sizeOf(context).width * 0.72).toDouble();

  static double heightFor(Attachment attachment, double width, double scale) {
    final ratio = attachment.width > 0 && attachment.height > 0 ? attachment.height / attachment.width : 1.0;
    return (width * ratio).clamp(120.0 * scale, 340.0 * scale).toDouble();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(attachmentBytesProvider(BlobRequest(attachment, BlobHolders.of(context))));
    final scale = ref.watch(mediaScaleProvider);
    final look = ImageLook.of(ref.watch(imageSkinProvider));
    final width = widthFor(context, scale);
    final height = heightFor(attachment, width, scale);
    final preview = attachment.previewBytes;
    final Widget image = switch (bytes) {
      AsyncData(:final value) => Image.memory(
        value,
        key: const ValueKey('full'),
        width: width,
        height: height,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: (width * 2).round(),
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
                Icon(Icons.broken_image_rounded, color: AppColors.ink(0.38), size: 40),
                const SizedBox(height: 6),
                Text(
                  mediaError(error),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.ink(0.54), fontSize: 11),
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
          SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.neonCyan)),
        ],
      ),
    };
    final card = Container(
      key: ValueKey('attachment_${attachment.blobId}'),
      width: width + look.padding.horizontal,
      decoration: look.frame,
      padding: look.padding,
      child: Stack(
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(look.radius), child: image),
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(look.radius),
                mouseCursor: SystemMouseCursors.click,
                onTap: bytes.hasValue ? () => openPhoto(context, attachment, bytes.value!) : null,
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
                icon: Icon(Icons.download_rounded, color: AppColors.textPrimary, size: 18),
                onPressed: () => saveAttachment(context, ref, attachment),
              ),
            ),
          ),
        ],
      ),
    );
    if (!bytes.hasValue) return card;
    return CopyImage(bytes: () async => bytes.value, child: card);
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
    final scale = ref.watch(mediaScaleProvider);
    final look = ImageLook.of(ref.watch(imageSkinProvider));
    final width = _ImageAttachment.widthFor(context, scale);
    final height = _ImageAttachment.heightFor(attachment, width, scale);
    final preview = attachment.previewBytes;
    final label = tx(
      en: 'Download ${formatBytes(attachment.size)}',
      pt: 'Baixar ${formatBytes(attachment.size)}',
      es: 'Descargar ${formatBytes(attachment.size)}',
    );
    return Container(
      key: ValueKey('manual_attachment_${attachment.blobId}'),
      width: width + look.padding.horizontal,
      decoration: look.frame,
      padding: look.padding,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(look.radius),
        child: SizedBox(
          width: width,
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
                    ? SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.neonCyan))
                    : FilledButton.icon(
                        key: ValueKey('download_attachment_${attachment.blobId}'),
                        style: FilledButton.styleFrom(backgroundColor: Colors.black87, foregroundColor: AppColors.textPrimary),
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
      final path = await _writeAttachment(media, widget.attachment, sources);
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
                    style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
                  ),
                  Text(formatBytes(widget.attachment.size), style: const TextStyle(color: Colors.grey, fontSize: 11)),
                ],
              ),
            ),
            _busy
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: StreamBuilder<void>(
                        stream: ref.read(mediaServiceProvider).downloadChanges,
                        builder: (context, _) => CircularProgressIndicator(
                          strokeWidth: 3,
                          color: AppColors.neonCyan,
                          value: ref.read(mediaServiceProvider).progressOf(widget.attachment),
                        ),
                      ),
                    ),
                  )
                : IconButton(
                    key: ValueKey('attachment_save_${widget.attachment.blobId}'),
                    tooltip: tx(en: 'Download', pt: 'Baixar', es: 'Descargar'),
                    icon: Icon(Icons.download_rounded, color: AppColors.ink(0.7)),
                    onPressed: _save,
                  ),
          ],
        ),
      ),
    );
  }
}

Future<void> openPhoto(BuildContext context, Attachment attachment, Uint8List bytes) {
  final gallery = ConversationGallery.maybeOf(context)?.photos();
  final start = gallery?.photos.indexWhere((photo) => photo.blobId == attachment.blobId) ?? -1;
  if (gallery == null || start < 0) return showImageViewer(context, attachment, bytes);
  return FullScreenMediaViewer.open(context, photos: gallery.photos, holders: gallery.holders, initialIndex: start);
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
            child: allowSave
                ? CopyImage(
                    bytes: () async => bytes,
                    child: TapAwayImage(
                      bytes: bytes,
                      padding: MediaQuery.paddingOf(context) + const EdgeInsets.only(top: FullScreenMediaViewer.barHeight),
                      onDismiss: () => Navigator.of(dialogContext).pop(),
                    ),
                  )
                : TapAwayImage(
                    bytes: bytes,
                    padding: MediaQuery.paddingOf(context) + const EdgeInsets.only(top: FullScreenMediaViewer.barHeight),
                    onDismiss: () => Navigator.of(dialogContext).pop(),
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
                        style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (allowSave)
                      IconButton(
                        tooltip: tx(en: 'Save', pt: 'Salvar', es: 'Guardar'),
                        icon: Icon(Icons.download_rounded, color: AppColors.textPrimary),
                        onPressed: () => saveAttachment(context, ref, attachment),
                      ),
                    IconButton(
                      key: const ValueKey('image_viewer_close'),
                      tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                      icon: Icon(Icons.close, color: AppColors.textPrimary),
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

class ImageLook {
  const ImageLook({required this.frame, required this.padding, required this.radius});

  final BoxDecoration frame;
  final EdgeInsets padding;
  final double radius;

  static ImageLook of(ImageSkin skin) => switch (skin) {
    ImageSkin.classic => ImageLook(
      frame: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.1), width: 0.5),
      ),
      padding: const EdgeInsets.all(4),
      radius: 12,
    ),
    ImageSkin.clean => const ImageLook(frame: BoxDecoration(), padding: EdgeInsets.zero, radius: 6),
    ImageSkin.rounded => const ImageLook(frame: BoxDecoration(), padding: EdgeInsets.zero, radius: 26),
    ImageSkin.neon => ImageLook(
      frame: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.accent, width: 1.6),
        boxShadow: [BoxShadow(color: AppColors.accent.withValues(alpha: 0.4), blurRadius: 14)],
      ),
      padding: const EdgeInsets.all(3),
      radius: 13,
    ),
    ImageSkin.polaroid => ImageLook(
      frame: BoxDecoration(
        color: const Color(0xFFFAFAF7),
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 10, offset: Offset(0, 4))],
      ),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 30),
      radius: 2,
    ),
  };
}

class ImageSkinPreview extends StatelessWidget {
  const ImageSkinPreview({super.key, required this.skin});

  final ImageSkin skin;

  @override
  Widget build(BuildContext context) {
    final look = ImageLook.of(skin);
    return Container(
      decoration: look.frame,
      padding: look.padding * 0.6,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(look.radius * 0.6),
        child: Container(
          width: 96,
          height: 64,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF5BC0EB), Color(0xFFFDE74C), Color(0xFFE55934)],
            ),
          ),
          alignment: Alignment.bottomCenter,
          child: const Icon(Icons.landscape_rounded, color: Color(0xFF2B3A55), size: 40),
        ),
      ),
    );
  }
}
