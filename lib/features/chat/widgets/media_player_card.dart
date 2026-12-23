import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../calls/providers/media_settings_provider.dart';
import '../../cast/services/cast_media_server.dart';
import '../../cast/widgets/cast_dialog.dart';
import '../../media/services/desktop_video_player.dart';
import '../../media/services/local_media_http_server.dart';
import '../../settings/providers/appearance_provider.dart';
import '../models/attachment.dart';
import '../providers/chat_providers.dart';
import '../services/media_service.dart';
import '../services/stream_url.dart';
import 'attachments.dart';

String _clock(Duration value) {
  final hours = value.inHours;
  final minutes = (value.inMinutes % 60).toString().padLeft(2, '0');
  final seconds = (value.inSeconds % 60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

bool playableInChat(Attachment attachment) => attachment.kind == AttachmentKind.file && Attachment.streamable(attachment.mime);

class _StreamedSourceAdapter implements MediaSource {
  final StreamedMedia _media;
  _StreamedSourceAdapter(this._media);

  @override
  Future<int?> size() async => _media.size;

  @override
  Future<void> ensure(int start, int end) => _media.ensure(start, end);

  @override
  Future<Uint8List?> read(int start, int end) => _media.read(start, end);
}

class MediaPlayerCard extends ConsumerStatefulWidget {
  const MediaPlayerCard({super.key, required this.attachment, required this.mine});

  final Attachment attachment;
  final bool mine;

  @override
  ConsumerState<MediaPlayerCard> createState() => _MediaPlayerCardState();
}

class _MediaPlayerCardState extends ConsumerState<MediaPlayerCard> {
  AudioPlayer? _audio;
  VideoPlayerController? _video;
  String? _url;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Timer? _refresh;
  bool _starting = false;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _stored = 0;
  double _speed = 1.0;
  bool _isMuted = false;
  double _volume = 1.0;
  bool _controlsVisible = true;
  Timer? _hideControls;

  Attachment get _attachment => widget.attachment;

  bool get _isVideo => _attachment.mime.startsWith('video/');

  bool get _available => !_attachment.streamed || canStreamMedia;

  @override
  void initState() {
    super.initState();
    if (_attachment.streamed) unawaited(_updateStored());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _hideControls?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_audio?.dispose());
    _video?.removeListener(_videoChanged);
    unawaited(_video?.dispose());
    final url = _url;
    if (url != null) unawaited(releaseUrl(url));
    super.dispose();
  }

  Future<void> _updateStored() async {
    // The periodic timer may fire after dispose(); `ref` is invalid by then.
    if (!mounted) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle == AppLifecycleState.paused || lifecycle == AppLifecycleState.hidden) return;
    final state = await ref.read(mediaServiceProvider).streamState(_attachment);
    if (!mounted || state == null || state.segments == 0) return;
    setState(() => _stored = state.available / state.segments);
    if (state.complete) _refresh?.cancel();
  }

  void _watchStorage() {
    if (!_attachment.streamed) return;
    _refresh?.cancel();
    _refresh = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(_updateStored()));
  }

  Future<String?> _prepare() async {
    final current = _url;
    if (current != null) return current;
    final messenger = ScaffoldMessenger.of(context);
    final media = ref.read(mediaServiceProvider);
    final holders = BlobHolders.of(context);
    setState(() => _starting = true);
    try {
      final String? url;
      if (_attachment.streamed) {
        final stream = media.stream(_attachment, holders);
        await stream.ensure(0, 1);
        url = await streamUrl(stream);
      } else {
        final bytes = await media.download(_attachment, holders: holders);
        url = await bytesUrl(_attachment.blobId, bytes, _attachment.name, _attachment.mime);
      }
      // The card may have been disposed while awaiting: dispose() already ran, so starting
      // the storage timer or keeping the URL here would leak both.
      if (!mounted) {
        if (url != null) unawaited(releaseUrl(url));
        return null;
      }
      if (_attachment.streamed) _watchStorage();
      return _url = url;
    } on MediaException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
      return null;
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _play() async {
    if (_isVideo) return _playVideo();
    final current = _audio;
    if (current != null) {
      _playing ? await current.pause() : await current.resume();
      return;
    }
    final url = await _prepare();
    if (url == null || !mounted) return;
    final player = _audio = AudioPlayer();
    _subscriptions
      ..add(player.onPositionChanged.listen((value) => mounted ? setState(() => _position = value) : null))
      ..add(player.onDurationChanged.listen((value) => mounted ? setState(() => _duration = value) : null))
      ..add(player.onPlayerStateChanged.listen((value) => mounted ? setState(() => _playing = value == PlayerState.playing) : null));
    await player.play(UrlSource(url, mimeType: _attachment.mime));
  }

  void _videoChanged() {
    final controller = _video;
    if (!mounted || controller == null) return;
    setState(() {
      _playing = controller.value.isPlaying;
      _position = controller.value.position;
      _duration = controller.value.duration;
    });
  }

  Future<void> _playVideo() async {
    final current = _video;
    if (current != null) {
      current.value.isPlaying ? await current.pause() : await current.play();
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final url = await _prepare();
    if (url == null || !mounted) return;
    final controller = VideoPlayerController.networkUrl(Uri.parse(url));
    setState(() {
      _video = controller;
      _starting = true;
    });
    try {
      await controller.initialize();
      controller.addListener(_videoChanged);
      _volume = ref.read(mediaSettingsProvider).defaultMediaVolume;
      await controller.setVolume(_isMuted ? 0.0 : _volume);
      await controller.play();
    } on Exception {
      if (mounted) setState(() => _video = null);
      unawaited(controller.dispose());
      final opened = await openInSystemPlayer(url);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            opened
                ? tx(
                    en: 'Playing in your video player. Keep NullPeer open while it plays.',
                    pt: 'Tocando no seu player de vídeo. Deixe o NullPeer aberto enquanto toca.',
                    es: 'Reproduciendo en tu reproductor de video. Deja NullPeer abierto mientras se reproduce.',
                  )
                : tx(en: 'Could not play this video.', pt: 'Não foi possível reproduzir este vídeo.', es: 'No se pudo reproducir este video.'),
          ),
          backgroundColor: opened ? null : AppColors.neonRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _cast() async {
    final media = ref.read(mediaServiceProvider);
    final holders = BlobHolders.of(context);
    try {
      MediaSource source;
      if (_attachment.streamed) {
        final stream = media.stream(_attachment, holders);
        await stream.ensure(0, 1);
        source = _StreamedSourceAdapter(stream);
      } else {
        final bytes = await media.download(_attachment, holders: holders);
        source = MemoryMediaSource(bytes);
      }
      if (!mounted) return;
      await showCastDialog(context, source: source, filename: _attachment.name, title: _attachment.name);
    } catch (_) {}
  }

  Future<void> _fullScreen() async {
    final url = _url;
    if (url == null) return;
    final controller = _video;
    if (controller != null) await controller.pause();
    if (!mounted) return;
    final position = await Navigator.of(context).push<Duration>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) =>
            FullScreenVideo(url: url, title: _attachment.name, start: controller?.value.position ?? Duration.zero, onCast: _cast, controller: controller),
      ),
    );
    if (position != null && mounted) {
      final video = _video;
      if (video != null) {
        await video.seekTo(position);
        await video.play();
      }
    }
  }

  Future<void> _seek(double fraction) async {
    if (_duration == Duration.zero) return;
    final target = _duration * fraction;
    final video = _video;
    if (video != null) {
      await video.seekTo(target);
    } else {
      await _audio?.seek(target);
    }
  }

  void _setVolume(double value) {
    _volume = value;
    _isMuted = value == 0;
    unawaited(_video?.setVolume(value));
    _showControls();
  }

  Future<void> _cycleSpeed() async {
    final controller = _video;
    if (controller == null) return;
    _speed = _speed >= 2.0 ? 1.0 : _speed + 0.5;
    await controller.setPlaybackSpeed(_speed);
    if (mounted) setState(() {});
  }

  Future<void> _toggleMute() async {
    final controller = _video;
    if (controller == null) return;
    _isMuted = !_isMuted;
    if (!_isMuted && _volume == 0) _volume = 1.0;
    await controller.setVolume(_isMuted ? 0.0 : _volume);
    _showControls();
  }

  double _scale = 1;

  double get _cardWidth => (280.0 * _scale).clamp(180.0, MediaQuery.sizeOf(context).width * 0.78).toDouble();
  double get _minWidth => 180.0;
  double get _minHeight => 158.0;
  double get _maxHeight => 380.0 * _scale;

  double get _aspectRatio {
    final value = _video?.value;
    final known = _attachment.width > 0 && _attachment.height > 0;
    if (known && DesktopVideoPlayer.active) return _attachment.width / _attachment.height;
    if (value != null && value.isInitialized && value.aspectRatio > 0) return value.aspectRatio;
    if (known) return _attachment.width / _attachment.height;
    return 16 / 9;
  }

  void _showControls({Duration after = const Duration(milliseconds: 2500)}) {
    _hideControls?.cancel();
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    if (_video?.value.isPlaying ?? false) {
      _hideControls = Timer(after, () {
        if (mounted && (_video?.value.isPlaying ?? false)) setState(() => _controlsVisible = false);
      });
    }
  }

  bool get _ended {
    final value = _video?.value;
    return value != null && value.isInitialized && !value.isPlaying && value.duration > Duration.zero && value.position >= value.duration;
  }

  IconData _centerIcon(bool playing) {
    if (!_available) return Icons.cloud_off_rounded;
    if (playing) return Icons.pause_rounded;
    return _ended ? Icons.replay_rounded : Icons.play_arrow_rounded;
  }

  Future<void> _togglePlayback() async {
    final controller = _video;
    if (_ended && controller != null) {
      await controller.seekTo(Duration.zero);
      await controller.play();
    } else {
      await _playVideo();
    }
    if (mounted) _showControls();
  }

  Widget _roundButton({required Key key, required String tooltip, required Widget icon, required VoidCallback? onPressed, double size = 34}) => SizedBox(
    width: size,
    height: size,
    child: IconButton(
      key: key,
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(backgroundColor: _look.button, side: _look.buttonSide),
      icon: icon,
      onPressed: onPressed,
    ),
  );

  Widget _poster() {
    final preview = _attachment.preview;
    if (preview.isNotEmpty) {
      return Image.memory(base64Decode(preview), fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => _placeholder());
    }
    return _placeholder();
  }

  Widget _placeholder() => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0E3A44), Color(0xFF0A1418)]),
    ),
    child: Center(child: Icon(Icons.movie_creation_outlined, size: 44, color: Colors.white.withValues(alpha: 0.18))),
  );

  Widget _centerButton({required bool playing}) {
    final Widget content = _starting
        ? Padding(
            padding: const EdgeInsets.all(18),
            child: CircularProgressIndicator(strokeWidth: 3, color: _look.icon),
          )
        : Icon(_centerIcon(playing), color: _look.icon, size: _look.center * 0.63, shadows: _look.iconShadow);
    return Semantics(
      button: true,
      label: playing ? tx(en: 'Pause', pt: 'Pausar', es: 'Pausar') : tx(en: 'Play', pt: 'Reproduzir', es: 'Reproducir'),
      child: GestureDetector(
        key: ValueKey('media_play_${_attachment.blobId}'),
        onTap: _available && !_starting ? _togglePlayback : null,
        child: MouseRegion(
          cursor: _available ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: _look.frosted(
            Container(
              width: _look.center,
              height: _look.center,
              decoration: BoxDecoration(
                color: _look.fill.withValues(alpha: _look.fill.a * (_available ? 1 : 0.55)),
                shape: BoxShape.circle,
                border: _look.ring,
                boxShadow: _look.glow,
              ),
              child: Center(child: content),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(Widget child) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(10)),
    child: DefaultTextStyle(
      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
      child: child,
    ),
  );

  String get _details => [
    formatBytes(_attachment.size),
    if (_attachment.streamed && _stored >= 1)
      tx(en: 'saved', pt: 'salvo', es: 'guardado')
    else if (_attachment.streamed && _stored > 0)
      tx(en: '${(_stored * 100).round()}% loaded', pt: '${(_stored * 100).round()}% carregado', es: '${(_stored * 100).round()}% cargado'),
  ].join(' · ');

  Widget _idleOverlay(Duration total) => Stack(
    fit: StackFit.expand,
    children: [
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, 0.25, 0.6, 1],
            colors: [Color(0x66000000), Color(0x00000000), Color(0x00000000), Color(0xCC000000)],
          ),
        ),
      ),
      Positioned(
        left: 10,
        top: 10,
        child: _chip(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_rounded, size: 13, color: Colors.white),
              if (total > Duration.zero) ...[const SizedBox(width: 4), Text(_clock(total))],
            ],
          ),
        ),
      ),
      Center(child: _centerButton(playing: false)),
      Positioned(
        left: 12,
        right: 4,
        bottom: 6,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _attachment.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  Text(_details, style: const TextStyle(color: Colors.white70, fontSize: 11)),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('media_save_${_attachment.blobId}'),
              tooltip: tx(en: 'Download', pt: 'Baixar', es: 'Descargar'),
              icon: const Icon(Icons.download_rounded, color: Colors.white),
              onPressed: () async {
                _watchStorage();
                await saveAttachment(context, ref, _attachment);
                if (_attachment.streamed) await _updateStored();
              },
            ),
          ],
        ),
      ),
      if (_attachment.streamed && _stored > 0 && _stored < 1)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: LinearProgressIndicator(value: _stored, minHeight: 2, color: AppColors.neonCyan, backgroundColor: Colors.white12),
        ),
    ],
  );

  Widget _playingOverlay(VideoPlayerController controller, Duration total) {
    final playing = controller.value.isPlaying;
    final progress = total.inMilliseconds == 0 ? 0.0 : (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    return AnimatedOpacity(
      opacity: _controlsVisible || !playing ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: IgnorePointer(
        ignoring: !(_controlsVisible || !playing),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.3, 0.6, 1],
                  colors: [Color(0x80000000), Color(0x00000000), Color(0x00000000), Color(0xCC000000)],
                ),
              ),
            ),
            Center(child: _centerButton(playing: playing)),
            Positioned(
              right: 8,
              top: 8,
              child: Row(
                children: [
                  _roundButton(
                    key: ValueKey('media_cast_${_attachment.blobId}'),
                    tooltip: tx(en: 'Cast to TV', pt: 'Transmitir para a TV', es: 'Transmitir a la TV'),
                    icon: const Icon(Icons.tv_rounded, color: Colors.white, size: 18),
                    onPressed: _cast,
                  ),
                  const SizedBox(width: 6),
                  _roundButton(
                    key: ValueKey('media_fullscreen_${_attachment.blobId}'),
                    tooltip: tx(en: 'Full screen', pt: 'Tela cheia', es: 'Pantalla completa'),
                    icon: const Icon(Icons.fullscreen_rounded, color: Colors.white, size: 20),
                    onPressed: _fullScreen,
                  ),
                ],
              ),
            ),
            Positioned(
              left: 4,
              right: 4,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      HoverVolume(
                        width: 120,
                        button: _roundButton(
                          key: ValueKey('media_mute_${_attachment.blobId}'),
                          tooltip: _isMuted ? tx(en: 'Unmute', pt: 'Ativar som', es: 'Activar sonido') : tx(en: 'Mute', pt: 'Silenciar', es: 'Silenciar'),
                          icon: Icon(_isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white, size: 17),
                          onPressed: () => unawaited(_toggleMute()),
                          size: 32,
                        ),
                        slider: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                          ),
                          child: Slider(
                            key: ValueKey('media_volume_${_attachment.blobId}'),
                            value: _isMuted ? 0.0 : _volume,
                            activeColor: Colors.white,
                            inactiveColor: Colors.white30,
                            onChanged: _setVolume,
                          ),
                        ),
                      ),
                      const Spacer(),
                      _roundButton(
                        key: ValueKey('media_speed_${_attachment.blobId}'),
                        tooltip: tx(en: 'Playback speed', pt: 'Velocidade de reprodução', es: 'Velocidad de reproducción'),
                        icon: Text(
                          '${_speed}x',
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                        onPressed: () => unawaited(_cycleSpeed()),
                        size: 32,
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                  Row(
                    children: [
                      const SizedBox(width: 6),
                      Text(_clock(_position), style: const TextStyle(color: Colors.white, fontSize: 11)),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                          ),
                          child: Slider(
                            key: ValueKey('media_seek_${_attachment.blobId}'),
                            value: progress,
                            secondaryTrackValue: _attachment.streamed ? _stored.clamp(0.0, 1.0) : null,
                            activeColor: _look.seek,
                            secondaryActiveColor: Colors.white38,
                            inactiveColor: Colors.white24,
                            onChanged: (value) {
                              _showControls();
                              unawaited(_seek(value));
                            },
                          ),
                        ),
                      ),
                      Text(_clock(total), style: const TextStyle(color: Colors.white, fontSize: 11)),
                      const SizedBox(width: 6),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _videoCard() {
    final controller = _video;
    final ready = controller != null && controller.value.isInitialized;
    final total = _duration > Duration.zero ? _duration : Duration(milliseconds: _attachment.durationMs);
    final ratio = _aspectRatio;
    final height = (_cardWidth / ratio).clamp(_minHeight, _maxHeight);
    final width = (height * ratio).clamp(_minWidth, _cardWidth);
    return Container(
      key: ValueKey('media_${_attachment.blobId}'),
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(_look.radius),
        border: Border.all(color: widget.mine ? AppColors.neonCyan.withValues(alpha: 0.35) : Colors.white12),
      ),
      child: MouseRegion(
        key: ValueKey('media_video_hover_${_attachment.blobId}'),
        onHover: ready ? (_) => _showControls() : null,
        onExit: ready ? (_) => _showControls(after: const Duration(milliseconds: 600)) : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (ready)
              GestureDetector(
                key: ValueKey('media_video_surface_${_attachment.blobId}'),
                behavior: HitTestBehavior.opaque,
                onTap: _showControls,
                child: DesktopVideoPlayer.active
                    ? VideoPlayer(controller)
                    : Center(
                        child: AspectRatio(
                          aspectRatio: controller.value.aspectRatio > 0 ? controller.value.aspectRatio : 16 / 9,
                          child: VideoPlayer(controller),
                        ),
                      ),
              )
            else
              _poster(),
            if (ready) _playingOverlay(controller, total) else _idleOverlay(total),
          ],
        ),
      ),
    );
  }

  PlayerLook _look = PlayerLook.of(PlayerSkin.classic);

  @override
  Widget build(BuildContext context) {
    _look = PlayerLook.of(ref.watch(playerSkinProvider));
    _scale = ref.watch(mediaScaleProvider);
    if (_isVideo) return _videoCard();
    const color = Colors.cyan;
    final total = _duration > Duration.zero ? _duration : Duration(milliseconds: _attachment.durationMs);
    final progress = total.inMilliseconds == 0 ? 0.0 : (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final active = _audio != null;
    return Container(
      key: ValueKey('media_${_attachment.blobId}'),
      width: 300,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: widget.mine ? const Color(0xFF0D3B43) : AppColors.bubbleFriend, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: _starting
                    ? Padding(
                        padding: const EdgeInsets.all(12),
                        child: CircularProgressIndicator(strokeWidth: 3, color: color),
                      )
                    : IconButton.filledTonal(
                        key: ValueKey('media_play_${_attachment.blobId}'),
                        tooltip: _playing ? tx(en: 'Pause', pt: 'Pausar', es: 'Pausar') : tx(en: 'Play', pt: 'Reproduzir', es: 'Reproducir'),
                        style: IconButton.styleFrom(backgroundColor: color.withValues(alpha: 0.15)),
                        icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: color),
                        onPressed: _available ? _play : null,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _attachment.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      [
                        formatBytes(_attachment.size),
                        if (total > Duration.zero) _clock(total),
                        if (_attachment.streamed && _stored >= 1)
                          tx(en: 'saved', pt: 'salvo', es: 'guardado')
                        else if (_attachment.streamed && _stored > 0)
                          tx(en: '${(_stored * 100).round()}% loaded', pt: '${(_stored * 100).round()}% carregado', es: '${(_stored * 100).round()}% cargado'),
                      ].join(' · '),
                      style: const TextStyle(color: Colors.grey, fontSize: 11),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('media_save_${_attachment.blobId}'),
                tooltip: tx(en: 'Download', pt: 'Baixar', es: 'Descargar'),
                icon: const Icon(Icons.download_rounded, color: Colors.white70),
                onPressed: () async {
                  _watchStorage();
                  await saveAttachment(context, ref, _attachment);
                  if (_attachment.streamed) await _updateStored();
                },
              ),
            ],
          ),
          if (active) ...[
            SliderTheme(
              data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6)),
              child: Slider(
                key: ValueKey('media_seek_${_attachment.blobId}'),
                value: progress,
                secondaryTrackValue: _attachment.streamed ? _stored.clamp(0.0, 1.0) : null,
                activeColor: color,
                secondaryActiveColor: Colors.white24,
                inactiveColor: Colors.white12,
                onChanged: (value) => unawaited(_seek(value)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_clock(_position), style: const TextStyle(color: Colors.white70, fontSize: 11)),
                  Text(_clock(total), style: const TextStyle(color: Colors.white70, fontSize: 11)),
                ],
              ),
            ),
          ] else if (_attachment.streamed && _stored > 0 && _stored < 1)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: LinearProgressIndicator(value: _stored, minHeight: 3, color: Colors.white38, backgroundColor: Colors.white12),
            ),
        ],
      ),
    );
  }
}

class FullScreenVideo extends StatefulWidget {
  const FullScreenVideo({super.key, required this.url, required this.title, this.start = Duration.zero, this.onCast, this.controller});

  final String url;
  final String title;
  final Duration start;
  final VoidCallback? onCast;
  final VideoPlayerController? controller;

  @override
  State<FullScreenVideo> createState() => _FullScreenVideoState();
}

class _FullScreenVideoState extends State<FullScreenVideo> {
  static const hideAfter = Duration(seconds: 3);
  static const skip = Duration(seconds: 5);

  late final VideoPlayerController _controller = widget.controller ?? VideoPlayerController.networkUrl(Uri.parse(widget.url));
  late double _volume = widget.controller?.value.volume ?? 1.0;
  late bool _isMuted = _volume == 0;
  late double _speed = widget.controller?.value.playbackSpeed ?? 1.0;
  final _focus = FocusNode();
  bool _failed = false;
  bool _controlsVisible = true;
  Timer? _hide;

  void _cycleSpeed() {
    _speed = _speed >= 2.0 ? 1.0 : _speed + 0.5;
    unawaited(_controller.setPlaybackSpeed(_speed));
    _wake();
  }

  void _toggleMute() {
    _isMuted = !_isMuted;
    if (!_isMuted && _volume == 0) _volume = 1.0;
    unawaited(_controller.setVolume(_isMuted ? 0.0 : _volume));
    _wake();
  }

  void _onVolumeChanged(double value) {
    _volume = value;
    _isMuted = value == 0;
    unawaited(_controller.setVolume(value));
    _wake();
  }

  void _togglePlay() {
    final value = _controller.value;
    if (value.isPlaying) {
      unawaited(_controller.pause());
    } else {
      if (value.duration > Duration.zero && value.position >= value.duration) unawaited(_controller.seekTo(Duration.zero));
      unawaited(_controller.play());
    }
    _wake();
  }

  void _skip(Duration delta) {
    final value = _controller.value;
    final target = value.position + delta;
    unawaited(_controller.seekTo(target < Duration.zero ? Duration.zero : (target > value.duration ? value.duration : target)));
    _wake();
  }

  void _wake() {
    _hide?.cancel();
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _hide = Timer(hideAfter, () {
      if (mounted && _controller.value.isPlaying) setState(() => _controlsVisible = false);
    });
  }

  void _surfaceTap() {
    if (!_controlsVisible) {
      _wake();
      return;
    }
    _togglePlay();
  }

  void _close() => Navigator.of(context).pop(_controller.value.position);

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.space || LogicalKeyboardKey.keyK:
        if (event is KeyDownEvent) _togglePlay();
      case LogicalKeyboardKey.arrowLeft:
        _skip(-skip);
      case LogicalKeyboardKey.arrowRight:
        _skip(skip);
      case LogicalKeyboardKey.escape:
        _close();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    unawaited(_start());
    _wake();
  }

  Future<void> _start() async {
    try {
      if (!_controller.value.isInitialized) await _controller.initialize();
      if (widget.start > Duration.zero) await _controller.seekTo(widget.start);
      await _controller.play();
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _changed() {
    if (!mounted) return;
    if (!_controller.value.isPlaying && !_controlsVisible) _controlsVisible = true;
    setState(() {});
  }

  @override
  void dispose() {
    _hide?.cancel();
    _focus.dispose();
    _controller.removeListener(_changed);
    if (widget.controller == null) unawaited(_controller.dispose());
    super.dispose();
  }

  Widget _iconButton({required Key key, required String tooltip, required Widget icon, required VoidCallback onPressed}) =>
      IconButton(key: key, tooltip: tooltip, icon: icon, color: Colors.white, onPressed: onPressed);

  Widget _topBar() => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xB3000000), Color(0x00000000)]),
    ),
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 8, 24),
        child: Row(
          children: [
            _iconButton(
              key: const ValueKey('fullscreen_video_close'),
              tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: _close,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            if (widget.onCast != null)
              _iconButton(
                key: const ValueKey('fullscreen_cast_button'),
                tooltip: tx(en: 'Cast to TV', pt: 'Transmitir para a TV', es: 'Transmitir a la TV'),
                icon: const Icon(Icons.tv_rounded),
                onPressed: widget.onCast!,
              ),
          ],
        ),
      ),
    ),
  );

  Widget _bottomBar(VideoPlayerValue value) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xCC000000), Color(0x00000000)]),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 28, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: VideoProgressIndicator(
                _controller,
                allowScrubbing: true,
                padding: const EdgeInsets.symmetric(vertical: 8),
                colors: VideoProgressColors(playedColor: AppColors.neonCyan, bufferedColor: Colors.white38, backgroundColor: Colors.white12),
              ),
            ),
            Row(
              children: [
                _iconButton(
                  key: const ValueKey('fullscreen_video_toggle'),
                  tooltip: value.isPlaying ? tx(en: 'Pause', pt: 'Pausar', es: 'Pausar') : tx(en: 'Play', pt: 'Reproduzir', es: 'Reproducir'),
                  icon: Icon(value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 30),
                  onPressed: _togglePlay,
                ),
                HoverVolume(
                  button: _iconButton(
                    key: const ValueKey('fullscreen_video_mute'),
                    tooltip: _isMuted ? tx(en: 'Unmute', pt: 'Ativar som', es: 'Activar sonido') : tx(en: 'Mute', pt: 'Silenciar', es: 'Silenciar'),
                    icon: Icon(_isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
                    onPressed: _toggleMute,
                  ),
                  slider: SliderTheme(
                    data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6)),
                    child: Slider(
                      key: const ValueKey('fullscreen_video_volume'),
                      value: _isMuted ? 0.0 : _volume,
                      activeColor: AppColors.neonCyan,
                      inactiveColor: Colors.white24,
                      onChanged: _onVolumeChanged,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text('${_clock(value.position)} / ${_clock(value.duration)}', style: const TextStyle(color: Colors.white, fontSize: 13)),
                const Spacer(),
                _iconButton(
                  key: const ValueKey('fullscreen_video_speed'),
                  tooltip: tx(en: 'Playback speed', pt: 'Velocidade de reprodução', es: 'Velocidad de reproducción'),
                  icon: Text(
                    '${_speed}x',
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  onPressed: _cycleSpeed,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final value = _controller.value;
    final visible = _controlsVisible || !value.isPlaying || _failed;
    return PopScope<Duration>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _close();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _key,
          child: MouseRegion(
            key: const ValueKey('fullscreen_video_area'),
            cursor: visible ? SystemMouseCursors.basic : SystemMouseCursors.none,
            onHover: (_) => _wake(),
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  key: const ValueKey('fullscreen_video_surface'),
                  behavior: HitTestBehavior.opaque,
                  onTap: value.isInitialized ? _surfaceTap : null,
                  child: Center(
                    child: _failed
                        ? Text(
                            tx(en: 'Could not play this video.', pt: 'Não foi possível reproduzir este vídeo.', es: 'No se pudo reproducir este video.'),
                            style: const TextStyle(color: Colors.white70),
                          )
                        : value.isInitialized
                        ? DesktopVideoPlayer.active
                              ? SizedBox.expand(child: VideoPlayer(_controller))
                              : AspectRatio(aspectRatio: value.aspectRatio, child: VideoPlayer(_controller))
                        : CircularProgressIndicator(color: AppColors.neonCyan),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: IgnorePointer(
                    ignoring: !visible,
                    child: AnimatedOpacity(opacity: visible ? 1 : 0, duration: const Duration(milliseconds: 250), child: _topBar()),
                  ),
                ),
                if (value.isInitialized)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      ignoring: !visible,
                      child: AnimatedOpacity(
                        key: const ValueKey('fullscreen_video_controls'),
                        opacity: visible ? 1 : 0,
                        duration: const Duration(milliseconds: 250),
                        child: _bottomBar(value),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PlayerLook {
  const PlayerLook({
    required this.fill,
    required this.icon,
    required this.center,
    required this.seek,
    required this.button,
    required this.radius,
    this.ring,
    this.glow,
    this.iconShadow,
    this.buttonSide,
    this.blur = false,
  });

  final Color fill;
  final Color icon;
  final double center;
  final Color seek;
  final Color button;
  final double radius;
  final Border? ring;
  final List<BoxShadow>? glow;
  final List<Shadow>? iconShadow;
  final BorderSide? buttonSide;
  final bool blur;

  static PlayerLook of(PlayerSkin skin) => switch (skin) {
    PlayerSkin.classic => PlayerLook(
      fill: Colors.white.withValues(alpha: 0.92),
      icon: Colors.black87,
      center: 60,
      seek: AppColors.accent,
      button: Colors.black.withValues(alpha: 0.45),
      radius: 16,
      glow: const [BoxShadow(color: Colors.black45, blurRadius: 12)],
    ),
    PlayerSkin.neon => PlayerLook(
      fill: Colors.black.withValues(alpha: 0.6),
      icon: AppColors.accent,
      center: 64,
      seek: AppColors.accent,
      button: Colors.black.withValues(alpha: 0.6),
      radius: 18,
      ring: Border.all(color: AppColors.accent, width: 2),
      glow: [BoxShadow(color: AppColors.accent.withValues(alpha: 0.55), blurRadius: 18)],
      iconShadow: [Shadow(color: AppColors.accent, blurRadius: 12)],
      buttonSide: BorderSide(color: AppColors.accent.withValues(alpha: 0.6)),
    ),
    PlayerSkin.minimal => const PlayerLook(
      fill: Colors.transparent,
      icon: Colors.white,
      center: 64,
      seek: Colors.white,
      button: Colors.transparent,
      radius: 8,
      iconShadow: [Shadow(color: Colors.black87, blurRadius: 10)],
    ),
    PlayerSkin.glass => PlayerLook(
      fill: Colors.white.withValues(alpha: 0.2),
      icon: Colors.white,
      center: 62,
      seek: Colors.white,
      button: Colors.white.withValues(alpha: 0.18),
      radius: 22,
      ring: Border.all(color: Colors.white.withValues(alpha: 0.45)),
      blur: true,
    ),
  };

  Widget frosted(Widget child) => blur
      ? DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0.04)],
            ),
          ),
          child: child,
        )
      : child;
}

class PlayerSkinPreview extends StatelessWidget {
  const PlayerSkinPreview({super.key, required this.skin});

  final PlayerSkin skin;

  @override
  Widget build(BuildContext context) {
    final look = PlayerLook.of(skin);
    return Container(
      width: 132,
      height: 78,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(look.radius.clamp(6, 16)),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1D4E89), Color(0xFF6A2C70), Color(0xFFF08A5D)]),
      ),
      child: Stack(
        children: [
          Center(
            child: look.frosted(
              Container(
                width: look.center * 0.5,
                height: look.center * 0.5,
                decoration: BoxDecoration(color: look.fill, shape: BoxShape.circle, border: look.ring, boxShadow: look.glow),
                child: Icon(Icons.play_arrow_rounded, color: look.icon, size: look.center * 0.36, shadows: look.iconShadow),
              ),
            ),
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: Stack(
              children: [
                Container(
                  height: 3,
                  decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                ),
                FractionallySizedBox(
                  widthFactor: 0.45,
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: look.seek,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: skin == PlayerSkin.neon ? [BoxShadow(color: look.seek, blurRadius: 6)] : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class HoverVolume extends StatefulWidget {
  const HoverVolume({super.key, required this.button, required this.slider, this.width = 110});

  final Widget button;
  final Widget slider;
  final double width;

  @override
  State<HoverVolume> createState() => _HoverVolumeState();
}

class _HoverVolumeState extends State<HoverVolume> {
  bool _hovering = false;
  bool _dragging = false;
  Timer? _hide;

  bool get _open => _hovering || _dragging || (_hide?.isActive ?? false);

  void _enter() {
    _hide?.cancel();
    setState(() => _hovering = true);
  }

  void _exit() {
    setState(() => _hovering = false);
    _linger(const Duration(milliseconds: 400));
  }

  void _linger(Duration duration) {
    _hide?.cancel();
    _hide = Timer(duration, () {
      if (mounted) setState(() {});
    });
    setState(() {});
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _enter(),
      onExit: (_) => _exit(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Listener(
            onPointerDown: (event) {
              if (event.kind != PointerDeviceKind.mouse) _linger(const Duration(seconds: 3));
            },
            child: widget.button,
          ),
          ClipRect(
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              alignment: Alignment.centerLeft,
              widthFactor: _open ? 1 : 0,
              child: IgnorePointer(
                ignoring: !_open,
                child: Listener(
                  onPointerDown: (_) => setState(() => _dragging = true),
                  onPointerUp: (event) {
                    setState(() => _dragging = false);
                    if (event.kind != PointerDeviceKind.mouse) _linger(const Duration(seconds: 2));
                  },
                  onPointerCancel: (_) => setState(() => _dragging = false),
                  child: SizedBox(width: widget.width, child: widget.slider),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
