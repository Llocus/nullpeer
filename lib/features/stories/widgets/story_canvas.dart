import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../../core/files/video_source.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../chat/models/attachment.dart';
import '../../chat/providers/chat_providers.dart';
import '../models/story.dart';
import 'story_style.dart';

class StoryText extends StatelessWidget {
  const StoryText({super.key, required this.text, required this.background, required this.font, required this.fontSize, required this.align});

  final String text;
  final int background;
  final int font;
  final double fontSize;
  final int align;

  @override
  Widget build(BuildContext context) => Container(
    color: StoryStyle.background(background),
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 80),
    child: SingleChildScrollView(
      child: SizedBox(
        width: double.infinity,
        child: Text(text, textAlign: StoryStyle.align(align), style: StoryStyle.text(font, fontSize)),
      ),
    ),
  );
}

class StoryCanvas extends ConsumerWidget {
  const StoryCanvas({super.key, required this.story, this.paused = false, this.muted = false, this.onReady, this.onProgress, this.onFinished});

  final Story story;
  final bool paused;
  final bool muted;
  final ValueChanged<Duration?>? onReady;
  final ValueChanged<double>? onProgress;
  final VoidCallback? onFinished;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attachment = story.attachment;
    if (story.kind == StoryKind.text || attachment == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onReady?.call(null));
      return StoryText(text: story.text, background: story.background, font: story.font, fontSize: story.fontSize, align: story.align);
    }
    final bytes = ref.watch(attachmentBytesProvider(BlobRequest(attachment, [story.author])));
    return switch (bytes) {
      AsyncData(:final value) =>
        story.kind == StoryKind.video
            ? StoryVideo(
                key: ValueKey('video_${story.id}'),
                bytes: value,
                attachment: attachment,
                paused: paused,
                muted: muted,
                fill: story.fill,
                onReady: onReady,
                onProgress: onProgress,
                onFinished: onFinished,
              )
            : _ReadyImage(story: story, bytes: value, onReady: onReady),
      AsyncError() => const StoryUnavailable(),
      _ => _Loading(attachment: attachment),
    };
  }
}

class _ReadyImage extends StatefulWidget {
  const _ReadyImage({required this.story, required this.bytes, this.onReady});

  final Story story;
  final Uint8List bytes;
  final ValueChanged<Duration?>? onReady;

  @override
  State<_ReadyImage> createState() => _ReadyImageState();
}

class _ReadyImageState extends State<_ReadyImage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onReady?.call(null));
  }

  @override
  Widget build(BuildContext context) => Container(
    color: Colors.black,
    child: StoryStyle.filtered(
      widget.story.filter,
      Image.memory(
        widget.bytes,
        key: ValueKey('story_image_${widget.story.id}'),
        fit: widget.story.fill ? BoxFit.cover : BoxFit.contain,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
      ),
    ),
  );
}

class _Loading extends StatelessWidget {
  const _Loading({required this.attachment});

  final Attachment attachment;

  @override
  Widget build(BuildContext context) {
    final preview = attachment.previewBytes;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (preview != null) Image.memory(preview, fit: BoxFit.cover, filterQuality: FilterQuality.medium) else const ColoredBox(color: Colors.black),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: AppColors.neonCyan),
              const SizedBox(height: 12),
              Text(
                tx(en: 'Loading over P2P...', pt: 'Carregando via P2P...', es: 'Cargando por P2P...'),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class StoryUnavailable extends StatelessWidget {
  const StoryUnavailable({super.key});

  @override
  Widget build(BuildContext context) => Container(
    color: Colors.black,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.cloud_off_rounded, color: Colors.white38, size: 48),
        const SizedBox(height: 12),
        Text(
          tx(
            en: 'Could not load this story. The author may be offline.',
            pt: 'Não foi possível carregar este story. O autor pode estar offline.',
            es: 'No se pudo cargar esta historia. El autor puede estar desconectado.',
          ),
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
      ],
    ),
  );
}

class StoryVideo extends StatefulWidget {
  const StoryVideo({
    super.key,
    required this.bytes,
    required this.attachment,
    this.paused = false,
    this.muted = false,
    this.fill = false,
    this.onReady,
    this.onProgress,
    this.onFinished,
  });

  final Uint8List bytes;
  final Attachment attachment;
  final bool paused;
  final bool muted;
  final bool fill;
  final ValueChanged<Duration?>? onReady;
  final ValueChanged<double>? onProgress;
  final VoidCallback? onFinished;

  @override
  State<StoryVideo> createState() => _StoryVideoState();
}

class _StoryVideoState extends State<StoryVideo> {
  VideoSource? _source;
  bool _failed = false;
  bool _finished = false;

  VideoPlayerController? get _controller => _source?.controller;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final source = await VideoSource.open(widget.bytes, widget.attachment.name, widget.attachment.mime);
      if (!mounted) {
        await source.dispose();
        return;
      }
      await source.controller.initialize();
      if (!mounted) {
        await source.dispose();
        return;
      }
      source.controller.addListener(_tick);
      await source.controller.setVolume(widget.muted ? 0 : 1);
      setState(() => _source = source);
      widget.onReady?.call(source.controller.value.duration);
      if (!widget.paused) await source.controller.play();
    } on Object {
      if (mounted) setState(() => _failed = true);
      widget.onReady?.call(null);
    }
  }

  void _tick() {
    final value = _controller?.value;
    if (value == null || !value.isInitialized) return;
    final total = value.duration.inMilliseconds;
    if (total > 0) widget.onProgress?.call((value.position.inMilliseconds / total).clamp(0, 1));
    if (!_finished && total > 0 && value.position >= value.duration && !value.isPlaying) {
      _finished = true;
      widget.onFinished?.call();
    }
  }

  @override
  void didUpdateWidget(StoryVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controller = _controller;
    if (controller == null) return;
    if (oldWidget.paused != widget.paused) unawaited(widget.paused ? controller.pause() : controller.play());
    if (oldWidget.muted != widget.muted) unawaited(controller.setVolume(widget.muted ? 0 : 1));
  }

  @override
  void dispose() {
    _controller?.removeListener(_tick);
    unawaited(_source?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_failed) return const StoryUnavailable();
    if (controller == null) return _Loading(attachment: widget.attachment);
    return ColoredBox(
      color: Colors.black,
      child: FittedBox(
        fit: widget.fill ? BoxFit.cover : BoxFit.contain,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(width: controller.value.size.width, height: controller.value.size.height, child: VideoPlayer(controller)),
      ),
    );
  }
}
