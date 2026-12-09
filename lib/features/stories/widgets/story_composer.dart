import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../chat/models/attachment.dart';
import '../../chat/services/media_service.dart';
import '../models/story.dart';
import '../providers/story_providers.dart';
import 'story_canvas.dart';
import 'story_privacy.dart';
import 'story_style.dart';

Future<void> showStoryComposer(BuildContext context) => showDialog<void>(context: context, barrierColor: Colors.black87, builder: (_) => const StoryComposer());

class StoryComposer extends ConsumerStatefulWidget {
  const StoryComposer({super.key});

  @override
  ConsumerState<StoryComposer> createState() => _StoryComposerState();
}

class _StoryComposerState extends ConsumerState<StoryComposer> {
  StoryKind _kind = StoryKind.text;
  final _text = TextEditingController();
  final _caption = TextEditingController();
  int _background = 0;
  int _font = 0;
  double _fontSize = 24;
  int _align = 0;
  int _filter = 0;
  bool _fill = false;
  PreparedFile? _image;
  PreparedFile? _video;
  Duration? _videoLength;
  bool _videoChecked = false;
  bool _publishing = false;
  String? _notice;
  Timer? _noticeTimer;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _caption.dispose();
    _noticeTimer?.cancel();
    super.dispose();
  }

  void _pill(String text) {
    _noticeTimer?.cancel();
    setState(() => _notice = text);
    _noticeTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  void _error(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), backgroundColor: AppColors.neonRed));

  Future<void> _pickImage() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    if (await file.length() > Attachment.maxSize) {
      _error(tx(en: 'This file is too large.', pt: 'Este arquivo é grande demais.', es: 'Este archivo es demasiado grande.'));
      return;
    }
    final prepared = await PreparedFile.prepare(await file.readAsBytes(), file.name, asImage: true);
    if (!mounted) return;
    if (prepared.kind != AttachmentKind.image) {
      _error(tx(en: 'This image could not be used.', pt: 'Não foi possível usar esta imagem.', es: 'No se pudo usar esta imagen.'));
      return;
    }
    setState(() => _image = prepared);
  }

  Future<void> _pickVideo() async {
    final file = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: Story.maxVideoDuration);
    if (file == null) return;
    if (await file.length() > Story.maxVideoBytes) {
      _error(
        tx(
          en: 'Videos can be up to ${Story.maxVideoBytes >> 20} MB.',
          pt: 'Vídeos podem ter até ${Story.maxVideoBytes >> 20} MB.',
          es: 'Los videos pueden tener hasta ${Story.maxVideoBytes >> 20} MB.',
        ),
      );
      return;
    }
    final prepared = await PreparedFile.prepare(await file.readAsBytes(), file.name);
    if (!mounted) return;
    if (!prepared.mime.startsWith('video/')) {
      _error(tx(en: 'Choose an MP4, WebM or MOV video.', pt: 'Escolha um vídeo MP4, WebM ou MOV.', es: 'Elige un video MP4, WebM o MOV.'));
      return;
    }
    setState(() {
      _video = prepared;
      _videoLength = null;
      _videoChecked = false;
    });
    _pill(tx(en: 'Video loaded!', pt: 'Vídeo carregado!', es: '¡Video cargado!'));
  }

  void _videoReady(Duration? duration) {
    if (!mounted) return;
    if (duration == null) {
      setState(() => _videoChecked = true);
      return;
    }
    if (duration > Story.maxVideoDuration + const Duration(seconds: 1)) {
      setState(() {
        _video = null;
        _videoLength = null;
      });
      _error(
        tx(
          en: 'Videos can be up to ${Story.maxVideoDuration.inSeconds} seconds.',
          pt: 'Vídeos podem ter até ${Story.maxVideoDuration.inSeconds} segundos.',
          es: 'Los videos pueden tener hasta ${Story.maxVideoDuration.inSeconds} segundos.',
        ),
      );
      return;
    }
    setState(() {
      _videoLength = duration;
      _videoChecked = true;
    });
  }

  bool get _ready => switch (_kind) {
    StoryKind.text => _text.text.trim().isNotEmpty,
    StoryKind.image => _image != null,
    StoryKind.video => _video != null && _videoChecked,
  };

  Future<void> _publish() async {
    if (!_ready || _publishing) return;
    setState(() => _publishing = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final caption = _caption.text.trim();
      final file = switch (_kind) {
        StoryKind.text => null,
        StoryKind.image => _image,
        StoryKind.video =>
          _video == null
              ? null
              : PreparedFile(
                  bytes: _video!.bytes,
                  name: _video!.name,
                  mime: _video!.mime,
                  kind: AttachmentKind.file,
                  durationMs: _videoLength?.inMilliseconds ?? 0,
                ),
      };
      final story = await ref
          .read(storyControllerProvider.notifier)
          .publish(
            Story(
              id: '',
              author: '',
              kind: _kind,
              createdAt: 0,
              text: _kind == StoryKind.text
                  ? _text.text.trim()
                  : caption.length > Story.maxCaption
                  ? caption.substring(0, Story.maxCaption)
                  : caption,
              background: _background,
              font: _font,
              fontSize: _fontSize,
              align: _align,
              filter: _kind == StoryKind.image ? _filter : 0,
              fill: _kind != StoryKind.text && _fill,
            ),
            file: file,
          );
      if (story == null) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              tx(
                en: 'You can have up to ${Story.maxPerAuthor} active stories.',
                pt: 'Você pode ter até ${Story.maxPerAuthor} stories ativos.',
                es: 'Puedes tener hasta ${Story.maxPerAuthor} historias activas.',
              ),
            ),
          ),
        );
        if (mounted) setState(() => _publishing = false);
        return;
      }
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(tx(en: 'Story published for 24 hours', pt: 'Story publicado por 24 horas', es: 'Historia publicada por 24 horas')),
        ),
      );
    } on MediaException {
      if (mounted) setState(() => _publishing = false);
      _error(tx(en: 'The file could not be prepared.', pt: 'Não foi possível preparar o arquivo.', es: 'No se pudo preparar el archivo.'));
    }
  }

  Widget _tab(StoryKind kind, IconData icon, String label) {
    final selected = _kind == kind;
    return Expanded(
      child: InkWell(
        key: ValueKey('story_tab_${kind.name}'),
        onTap: _publishing ? null : () => setState(() => _kind = kind),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.neonCyan.withValues(alpha: 0.15) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? AppColors.neonCyan : Colors.white12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: selected ? AppColors.neonCyan : Colors.white70),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(color: selected ? AppColors.neonCyan : Colors.white70, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tool(IconData icon, String tooltip, VoidCallback onPressed, {Key? key}) => IconButton(
    key: key,
    tooltip: tooltip,
    icon: Icon(icon, color: Colors.white, size: 20),
    style: IconButton.styleFrom(backgroundColor: Colors.black.withValues(alpha: 0.5)),
    onPressed: onPressed,
  );

  Widget _picker(IconData icon, String label, VoidCallback onTap, String key) => Center(
    child: InkWell(
      key: ValueKey(key),
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.neonCyan.withValues(alpha: 0.5)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppColors.neonCyan, size: 42),
            const SizedBox(height: 10),
            Text(
              label,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _stage() {
    switch (_kind) {
      case StoryKind.text:
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: StoryStyle.background(_background)),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 64),
                child: TextField(
                  key: const ValueKey('story_text'),
                  controller: _text,
                  autofocus: true,
                  maxLines: null,
                  maxLength: Story.maxText,
                  textAlign: StoryStyle.align(_align),
                  style: StoryStyle.text(_font, _fontSize),
                  cursorColor: AppColors.neonCyan,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    counterText: '',
                    hintText: tx(en: 'What are you thinking?', pt: 'O que você está pensando?', es: '¿Qué estás pensando?'),
                    hintStyle: StoryStyle.text(_font, _fontSize).copyWith(color: Colors.white38, shadows: const []),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: Column(
                children: [
                  _tool(Icons.palette_outlined, tx(en: 'Change color', pt: 'Mudar Cor', es: 'Cambiar color'), () {
                    setState(() => _background = (_background + 1) % StoryStyle.backgrounds.length);
                    _pill(tx(en: 'Color changed', pt: 'Cor alterada', es: 'Color cambiado'));
                  }, key: const ValueKey('story_color')),
                  const SizedBox(height: 6),
                  _tool(Icons.text_fields_rounded, tx(en: 'Font', pt: 'Fonte', es: 'Fuente'), () {
                    setState(() => _font = (_font + 1) % StoryStyle.fontCount);
                    _pill(
                      tx(en: 'Font: ${StoryStyle.fontName(_font)}', pt: 'Fonte: ${StoryStyle.fontName(_font)}', es: 'Fuente: ${StoryStyle.fontName(_font)}'),
                    );
                  }, key: const ValueKey('story_font')),
                  const SizedBox(height: 6),
                  _tool(Icons.format_align_center_rounded, tx(en: 'Alignment', pt: 'Alinhamento', es: 'Alineación'), () {
                    setState(() => _align = (_align + 1) % StoryStyle.aligns.length);
                    _pill(
                      tx(
                        en: 'Alignment: ${StoryStyle.alignName(_align)}',
                        pt: 'Alinhamento: ${StoryStyle.alignName(_align)}',
                        es: 'Alineación: ${StoryStyle.alignName(_align)}',
                      ),
                    );
                  }, key: const ValueKey('story_align')),
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 64,
              bottom: 8,
              child: Row(
                children: [
                  const Icon(Icons.format_size_rounded, color: Colors.white70, size: 18),
                  Expanded(
                    child: Slider(
                      key: const ValueKey('story_size'),
                      value: _fontSize,
                      min: Story.minFontSize,
                      max: 48,
                      activeColor: AppColors.neonCyan,
                      label: tx(en: 'Size: ${_fontSize.toInt()}', pt: 'Tamanho: ${_fontSize.toInt()}', es: 'Tamaño: ${_fontSize.toInt()}'),
                      divisions: 17,
                      onChanged: (value) => setState(() => _fontSize = value),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      case StoryKind.image:
        final image = _image;
        if (image == null) {
          return _picker(Icons.add_photo_alternate_outlined, tx(en: 'Choose photo', pt: 'Escolher Foto', es: 'Elegir foto'), _pickImage, 'story_pick_image');
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: Colors.black,
              child: StoryStyle.filtered(_filter, Image.memory(image.bytes, fit: _fill ? BoxFit.cover : BoxFit.contain)),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: Column(
                children: [
                  _tool(Icons.photo_library_outlined, tx(en: 'Change image', pt: 'Trocar Imagem', es: 'Cambiar imagen'), _pickImage),
                  const SizedBox(height: 6),
                  _tool(Icons.auto_awesome_outlined, tx(en: 'Filter', pt: 'Filtro', es: 'Filtro'), () {
                    setState(() => _filter = (_filter + 1) % StoryStyle.filterCount);
                    _pill(
                      tx(
                        en: 'Filter: ${StoryStyle.filterName(_filter)}',
                        pt: 'Filtro: ${StoryStyle.filterName(_filter)}',
                        es: 'Filtro: ${StoryStyle.filterName(_filter)}',
                      ),
                    );
                  }, key: const ValueKey('story_filter')),
                  const SizedBox(height: 6),
                  _fitTool(),
                ],
              ),
            ),
          ],
        );
      case StoryKind.video:
        final video = _video;
        if (video == null) {
          return _picker(Icons.video_library_outlined, tx(en: 'Choose video', pt: 'Escolher Vídeo', es: 'Elegir video'), _pickVideo, 'story_pick_video');
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            StoryVideo(
              key: ValueKey('composer_video_${video.name}_${video.bytes.length}'),
              bytes: video.bytes,
              attachment: _previewAttachment(video.bytes, video.name, video.mime),
              muted: true,
              fill: _fill,
              onReady: _videoReady,
            ),
            Positioned(
              right: 8,
              top: 8,
              child: Column(
                children: [
                  _tool(Icons.video_library_outlined, tx(en: 'Change video', pt: 'Trocar Vídeo', es: 'Cambiar video'), _pickVideo),
                  const SizedBox(height: 6),
                  _fitTool(),
                ],
              ),
            ),
          ],
        );
    }
  }

  Attachment _previewAttachment(Uint8List bytes, String name, String mime) =>
      Attachment(blobId: '', key: '', digest: '', name: name, mime: mime, size: bytes.length, kind: AttachmentKind.file);

  Widget _fitTool() => _tool(
    _fill ? Icons.fit_screen_outlined : Icons.crop_free_rounded,
    _fill ? tx(en: 'Fit to screen', pt: 'Ajustar à Tela', es: 'Ajustar a la pantalla') : tx(en: 'Fill screen', pt: 'Preencher Tela', es: 'Llenar pantalla'),
    () {
      setState(() => _fill = !_fill);
      _pill(
        _fill
            ? tx(en: 'Mode: Fill screen', pt: 'Modo: Preencher Tela', es: 'Modo: llenar pantalla')
            : tx(en: 'Mode: Fit to screen', pt: 'Modo: Ajustar à Tela', es: 'Modo: ajustar a la pantalla'),
      );
    },
    key: const ValueKey('story_fit'),
  );

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final mobile = size.width < 600;
    final height = mobile ? size.height : (size.height - 24).clamp(560.0, 1100.0);
    final width = mobile ? size.width : (height * 9 / 16).clamp(380.0, size.width * 0.85);
    final privacy = ref.watch(storyControllerProvider.select((state) => state.privacy));
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: mobile ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Container(
        key: const ValueKey('story_composer'),
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: mobile ? BorderRadius.zero : BorderRadius.circular(16),
          border: mobile ? null : Border.all(color: AppColors.neonCyan.withValues(alpha: 0.3)),
        ),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tx(en: 'Publish story', pt: 'Publicar Story', es: 'Publicar historia'),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
                      ),
                    ),
                    TextButton.icon(
                      key: const ValueKey('story_privacy'),
                      onPressed: _publishing ? null : () => showStoryPrivacy(context),
                      icon: const Icon(Icons.lock_outline, size: 16, color: AppColors.neonCyan),
                      label: Text(privacyLabel(privacy), style: const TextStyle(color: AppColors.neonCyan, fontSize: 12)),
                    ),
                    IconButton(
                      tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: _publishing ? null : () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    _tab(StoryKind.text, Icons.text_fields_rounded, tx(en: 'Text', pt: 'Texto', es: 'Texto')),
                    const SizedBox(width: 8),
                    _tab(StoryKind.image, Icons.photo_outlined, tx(en: 'Photo', pt: 'Foto', es: 'Foto')),
                    const SizedBox(width: 8),
                    _tab(StoryKind.video, Icons.videocam_outlined, tx(en: 'Video', pt: 'Vídeo', es: 'Video')),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _stage(),
                        if (_notice case final notice?)
                          Positioned(
                            top: 12,
                            left: 0,
                            right: 0,
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.85),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: AppColors.neonCyan.withValues(alpha: 0.6)),
                                ),
                                child: Text(
                                  notice,
                                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_kind != StoryKind.text)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: TextField(
                    key: const ValueKey('story_caption'),
                    controller: _caption,
                    maxLength: Story.maxCaption,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: tx(en: 'Add a caption...', pt: 'Adicionar uma legenda...', es: 'Añadir un pie de foto...'),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('story_publish'),
                    onPressed: _ready && !_publishing ? _publish : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.neonCyan,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: _publishing
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                        : const Icon(Icons.send_rounded, size: 18),
                    label: Text(
                      tx(en: 'Publish', pt: 'Publicar', es: 'Publicar'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
