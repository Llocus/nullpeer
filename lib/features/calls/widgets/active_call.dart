import 'soundboard_panel.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/platform/desktop_window.dart';
import '../../../core/theme.dart';
import '../../chat/models/contact.dart';
import '../../chat/providers/chat_providers.dart';
import '../models/call.dart';
import '../providers/call_providers.dart';
import 'fullscreen_stream.dart';
import 'peer_volume.dart';

String formatCallDuration(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

class CallClock extends StatefulWidget {
  const CallClock({super.key, required this.startedAt, required this.builder});

  final int startedAt;
  final Widget Function(BuildContext context, Duration elapsed) builder;

  @override
  State<CallClock> createState() => _CallClockState();
}

class _CallClockState extends State<CallClock> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = widget.startedAt == 0 ? Duration.zero : DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(widget.startedAt));
    return widget.builder(context, elapsed.isNegative ? Duration.zero : elapsed);
  }
}

class ActiveCallView extends ConsumerStatefulWidget {
  const ActiveCallView({super.key, this.compact = false, this.chatVisible = false, this.onToggleChat, this.onToggleSidebar, this.sidebarHidden = false});

  final bool compact;
  final bool chatVisible;
  final VoidCallback? onToggleChat;
  final VoidCallback? onToggleSidebar;
  final bool sidebarHidden;

  @override
  ConsumerState<ActiveCallView> createState() => _ActiveCallViewState();
}

class _ActiveCallViewState extends ConsumerState<ActiveCallView> {
  bool _fullscreen = false;
  bool _showFullscreenControls = false;
  Timer? _controlsTimer;
  bool _grid = false;
  bool _swapFocus = false;

  bool get _isMobile => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void dispose() {
    _controlsTimer?.cancel();
    if (_fullscreen) {
      if (_isMobile) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
        SystemChrome.setPreferredOrientations(const []);
      } else {
        DesktopWindow.setFullscreen(false);
      }
    }
    super.dispose();
  }

  void _toggleFullscreen() {
    setState(() {
      _fullscreen = !_fullscreen;
      _showFullscreenControls = false;
    });
    if (_isMobile) {
      if (_fullscreen) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
        SystemChrome.setPreferredOrientations(const []);
      }
    } else {
      DesktopWindow.setFullscreen(_fullscreen);
    }
  }

  void _showControlsTemporarily() {
    _controlsTimer?.cancel();
    setState(() => _showFullscreenControls = true);
    _controlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _showFullscreenControls = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final call = ref.watch(callControllerProvider);
    if (call == null || call.ringing) return const SizedBox.shrink();
    final contact = ref.watch(contactProvider(call.peerId));
    final controller = ref.read(callControllerProvider.notifier);
    final link = controller.service?.link;
    if (widget.compact) return _CompactBar(call: call, contact: contact, controller: controller, onExpand: widget.onToggleChat);

    return Container(
      key: const ValueKey('active_call'),
      color: const Color(0xFF0B0D10),
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 720;
          final controlsHeight = wide ? 104.0 : 120.0;
          final topHeight = 64.0 * MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
          final name = contact?.name ?? tx(en: 'Friend', pt: 'Amigo', es: 'Amigo');
          final volumes = controller.volumes;
          final showBars = !_fullscreen || _showFullscreenControls;

          Widget stage;
          if (call.phase != CallPhase.active) {
            stage = _Waiting(
              name: name,
              outgoing: call.phase == CallPhase.outgoing,
              local: _LocalTile(call: call, view: link?.localView(), wide: wide),
            );
          } else {
            final remoteTile = _Tile(
              key: const ValueKey('call_remote'),
              name: name,
              italic: contact?.nicknamed ?? false,
              radius: wide ? 20 : 0,
              video: call.remoteVideo ? link?.remoteView(contain: call.remoteScreenSharing) : null,
              micOff: call.remoteMicOff,
              showName: _grid || _swapFocus,
              onFullscreen: call.remoteVideo && link != null
                  ? () => openFullscreenStream(
                      context,
                      video: (_) => link.remoteView(contain: true),
                      title: call.remoteScreenSharing
                          ? tx(en: '$name’s screen', pt: 'Tela de $name', es: 'Pantalla de $name')
                          : tx(en: '$name’s video', pt: 'Vídeo de $name', es: 'Video de $name'),
                      controls: volumes == null
                          ? null
                          : VolumeSlider(
                              label: call.remoteScreenSharing
                                  ? tx(en: 'Stream volume', pt: 'Volume da transmissão', es: 'Volumen de la transmisión')
                                  : tx(en: 'Voice volume', pt: 'Volume da voz', es: 'Volumen de la voz'),
                              icon: Icons.volume_up_rounded,
                              volumes: volumes,
                              userId: call.peerId,
                              stream: call.remoteScreenSharing,
                              compact: true,
                            ),
                    )
                  : null,
              onVolume: volumes == null
                  ? null
                  : () => showPeerVolume(context, volumes: volumes, userId: call.peerId, name: name, streaming: call.remoteScreenSharing),
              onTap: _grid ? null : () => setState(() => _swapFocus = false),
            );

            final localTile = _LocalTile(
              call: call,
              view: link?.localView(),
              wide: wide,
              onTap: _grid || call.screenSharing ? null : () => setState(() => _swapFocus = true),
            );

            if (_grid) {
              stage = Padding(
                padding: const EdgeInsets.all(8),
                child: wide
                    ? Row(
                        children: [
                          Expanded(child: remoteTile),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _Tile(
                              key: const ValueKey('call_local_grid'),
                              name: tx(en: 'You', pt: 'Você', es: 'Tú'),
                              radius: 20,
                              video: call.localVideo ? link?.localView() : null,
                              micOff: call.micOff,
                              deafened: call.deafened,
                              showName: true,
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          Expanded(child: remoteTile),
                          const SizedBox(height: 8),
                          Expanded(
                            child: _Tile(
                              key: const ValueKey('call_local_grid'),
                              name: tx(en: 'You', pt: 'Você', es: 'Tú'),
                              radius: 12,
                              video: call.localVideo ? link?.localView() : null,
                              micOff: call.micOff,
                              deafened: call.deafened,
                              showName: true,
                            ),
                          ),
                        ],
                      ),
              );
            } else {
              final localFocused = _swapFocus && !call.screenSharing;
              final mainTile = localFocused
                  ? _Tile(
                      key: const ValueKey('call_local_main'),
                      name: tx(en: 'You', pt: 'Você', es: 'Tú'),
                      radius: wide ? 20 : 0,
                      video: call.localVideo ? link?.localView() : null,
                      micOff: call.micOff,
                      deafened: call.deafened,
                      showName: true,
                    )
                  : remoteTile;

              final pipTile = localFocused ? remoteTile : localTile;

              stage = Stack(
                children: [
                  Positioned.fill(child: mainTile),
                  Positioned(right: wide ? 16 : 12, bottom: 16, child: pipTile),
                ],
              );
            }
          }

          if (_fullscreen) {
            stage = GestureDetector(behavior: HitTestBehavior.translucent, onTap: _showControlsTemporarily, child: stage);
          }

          return Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    _fullscreen ? 0 : (wide ? 16 : 0),
                    _fullscreen ? 0 : topHeight,
                    _fullscreen ? 0 : (wide ? 16 : 0),
                    _fullscreen ? 0 : controlsHeight,
                  ),
                  child: stage,
                ),
              ),
              if (showBars)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _TopBar(
                    call: call,
                    name: name,
                    height: topHeight,
                    chatVisible: widget.chatVisible,
                    onToggleChat: widget.onToggleChat,
                    onToggleSidebar: widget.onToggleSidebar,
                    sidebarHidden: widget.sidebarHidden,
                    grid: _grid,
                    onToggleLayout: () => setState(() => _grid = !_grid),
                    fullscreen: _fullscreen,
                    onToggleFullscreen: _toggleFullscreen,
                  ),
                ),
              if (showBars)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 16, top: 8),
                      child: Center(
                        child: CallControls(call: call, size: wide ? 52 : 56),
                      ),
                    ),
                  ),
                ),
              if (_fullscreen)
                Positioned(
                  top: 8,
                  right: 8,
                  child: SafeArea(
                    child: Material(
                      color: Colors.black54,
                      shape: const CircleBorder(),
                      child: IconButton(
                        key: const ValueKey('call_exit_fullscreen'),
                        tooltip: tx(en: 'Exit full screen', pt: 'Sair da tela cheia', es: 'Salir de pantalla completa'),
                        icon: const Icon(Icons.fullscreen_exit_rounded, color: Colors.white),
                        onPressed: _toggleFullscreen,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.call,
    required this.name,
    required this.height,
    required this.chatVisible,
    this.onToggleChat,
    this.onToggleSidebar,
    this.sidebarHidden = false,
    required this.grid,
    required this.onToggleLayout,
    required this.fullscreen,
    required this.onToggleFullscreen,
  });

  final Call call;
  final String name;
  final double height;
  final bool chatVisible;
  final VoidCallback? onToggleChat;
  final VoidCallback? onToggleSidebar;
  final bool sidebarHidden;
  final bool grid;
  final VoidCallback onToggleLayout;
  final bool fullscreen;
  final VoidCallback onToggleFullscreen;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xCC0D1117), Color(0x000D1117)]),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(Icons.lock_outline, size: 12, color: AppColors.neonCyan),
                    const SizedBox(width: 4),
                    CallClock(
                      startedAt: call.startedAt,
                      builder: (context, elapsed) => Text(formatCallDuration(elapsed), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tx(en: 'Encrypted', pt: 'Criptografada', es: 'Cifrada'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white38, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (onToggleSidebar != null)
            IconButton(
              key: const ValueKey('call_toggle_sidebar'),
              tooltip: sidebarHidden
                  ? tx(en: 'Show direct messages', pt: 'Mostrar mensagens diretas', es: 'Mostrar mensajes directos')
                  : tx(en: 'Hide direct messages', pt: 'Ocultar mensagens diretas', es: 'Ocultar mensajes directos'),
              icon: Icon(sidebarHidden ? Icons.view_sidebar_outlined : Icons.view_sidebar_rounded, color: Colors.white),
              onPressed: onToggleSidebar,
            ),
          IconButton(
            key: const ValueKey('call_layout_toggle'),
            tooltip: grid
                ? tx(en: 'Spotlight view', pt: 'Visão em destaque', es: 'Vista destacada')
                : tx(en: 'Grid view', pt: 'Visão em grade', es: 'Vista en cuadrícula'),
            icon: Icon(grid ? Icons.view_quilt_rounded : Icons.grid_view_rounded, color: Colors.white),
            onPressed: onToggleLayout,
          ),
          IconButton(
            key: const ValueKey('call_fullscreen_toggle'),
            tooltip: fullscreen
                ? tx(en: 'Exit full screen', pt: 'Sair da tela cheia', es: 'Salir de pantalla completa')
                : tx(en: 'Full screen', pt: 'Tela cheia', es: 'Pantalla completa'),
            icon: Icon(fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: Colors.white),
            onPressed: onToggleFullscreen,
          ),
          if (onToggleChat != null)
            IconButton(
              key: const ValueKey('call_toggle_chat'),
              tooltip: chatVisible
                  ? tx(en: 'Hide chat', pt: 'Ocultar conversa', es: 'Ocultar chat')
                  : tx(en: 'Show chat', pt: 'Mostrar conversa', es: 'Mostrar chat'),
              icon: Icon(chatVisible ? Icons.chat_bubble_rounded : Icons.chat_bubble_outline_rounded, color: Colors.white),
              onPressed: onToggleChat,
            ),
        ],
      ),
    ),
  );
}

class CallControls extends ConsumerWidget {
  const CallControls({super.key, required this.call, required this.size});

  final Call call;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(callControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final live = call.live;
    Future<void> camera() async {
      if (!await controller.toggleCamera()) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(tx(en: 'Could not turn the camera on.', pt: 'Não foi possível ligar a câmera.', es: 'No se pudo activar la cámara.')),
          ),
        );
      }
    }

    Future<void> screen() async {
      if (!await controller.toggleScreen() && !call.screenSharing) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              tx(en: 'Screen sharing was not started.', pt: 'O compartilhamento de tela não começou.', es: 'No se inició el uso compartido de pantalla.'),
            ),
          ),
        );
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF14171B).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(40),
        boxShadow: kIsWeb ? const [] : [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 16)],
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CallButton(
              key: const ValueKey('call_microphone'),
              tooltip: call.micOff
                  ? tx(en: 'Unmute', pt: 'Ligar microfone', es: 'Activar micrófono')
                  : tx(en: 'Mute', pt: 'Silenciar microfone', es: 'Silenciar micrófono'),
              icon: call.micOff ? Icons.mic_off_rounded : Icons.mic_rounded,
              active: call.micOff,
              size: size,
              onPressed: live ? controller.toggleMicrophone : null,
            ),
            const SizedBox(width: 10),
            CallButton(
              key: const ValueKey('call_sound'),
              tooltip: call.deafened
                  ? tx(en: 'Turn call sound on', pt: 'Ligar o som da chamada', es: 'Activar el sonido de la llamada')
                  : tx(en: 'Mute call sound', pt: 'Silenciar o som da chamada', es: 'Silenciar el sonido de la llamada'),
              icon: call.deafened ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              active: call.deafened,
              size: size,
              onPressed: live ? controller.toggleDeafened : null,
            ),
            const SizedBox(width: 10),
            CallButton(
              key: const ValueKey('call_camera'),
              tooltip: call.cameraOff
                  ? tx(en: 'Turn camera on', pt: 'Ligar câmera', es: 'Activar cámara')
                  : tx(en: 'Turn camera off', pt: 'Desligar câmera', es: 'Desactivar cámara'),
              icon: call.cameraOff ? Icons.videocam_off_rounded : Icons.videocam_rounded,
              active: call.cameraOff,
              size: size,
              onPressed: live ? camera : null,
            ),
            if (controller.canShareScreen) ...[
              const SizedBox(width: 10),
              CallButton(
                key: const ValueKey('call_screen'),
                tooltip: call.screenSharing
                    ? tx(en: 'Stop sharing screen', pt: 'Parar de compartilhar a tela', es: 'Dejar de compartir pantalla')
                    : tx(en: 'Share screen', pt: 'Compartilhar tela', es: 'Compartir pantalla'),
                icon: call.screenSharing ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded,
                active: call.screenSharing,
                size: size,
                onPressed: call.phase == CallPhase.active ? screen : null,
              ),
            ],
            const SizedBox(width: 10),
            SoundboardButton(size: size, deafened: call.deafened, enabled: call.phase == CallPhase.active),
            const SizedBox(width: 18),
            CallButton(
              key: const ValueKey('call_hang_up'),
              tooltip: tx(en: 'End call', pt: 'Encerrar chamada', es: 'Finalizar llamada'),
              icon: Icons.call_end_rounded,
              active: true,
              hangUp: true,
              size: size + 8,
              onPressed: controller.hangUp,
            ),
          ],
        ),
      ),
    );
  }
}

class CallButton extends StatelessWidget {
  const CallButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.active,
    required this.size,
    required this.onPressed,
    this.hangUp = false,
  });

  final String tooltip;
  final IconData icon;
  final bool active;
  final bool hangUp;
  final double size;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      toggled: hangUp ? null : active,
      label: tooltip,
      child: Opacity(
        opacity: onPressed == null ? 0.45 : 1,
        child: Material(
          color: hangUp ? AppColors.neonRed : (active ? Colors.white : const Color(0xFF2B2F36)),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(icon, size: size * 0.46, color: hangUp || !active ? Colors.white : Colors.black),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.name, required this.outgoing, required this.local});

  final String name;
  final bool outgoing;
  final Widget local;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Initial(name: name, radius: 48),
              const SizedBox(height: 20),
              SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.neonCyan)),
              const SizedBox(height: 14),
              Text(
                outgoing ? tx(en: 'Calling…', pt: 'Chamando…', es: 'Llamando…') : tx(en: 'Connecting…', pt: 'Conectando…', es: 'Conectando…'),
                key: const ValueKey('call_waiting'),
                style: const TextStyle(color: Colors.white70, fontSize: 15),
              ),
            ],
          ),
        ),
      ),
      Positioned(right: 16, bottom: 16, child: local),
    ],
  );
}

class _LocalTile extends StatelessWidget {
  const _LocalTile({required this.call, required this.view, required this.wide, this.onTap});

  final Call call;
  final Widget? view;
  final bool wide;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: wide ? 220 : 108,
    height: wide ? 124 : 150,
    child: _Tile(
      key: const ValueKey('call_local'),
      name: tx(en: 'You', pt: 'Você', es: 'Tú'),
      radius: 16,
      compact: true,
      video: call.localVideo ? view : null,
      micOff: call.micOff,
      deafened: call.deafened,
      onTap: onTap,
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.name,
    required this.radius,
    this.video,
    this.micOff = false,
    this.deafened = false,
    this.compact = false,
    this.showName = true,
    this.italic = false,
    this.onTap,
    this.onFullscreen,
    this.onVolume,
  });

  final VoidCallback? onVolume;
  final String name;
  final double radius;
  final Widget? video;
  final bool micOff;
  final bool deafened;
  final bool compact;
  final bool showName;
  final bool italic;
  final VoidCallback? onTap;
  final VoidCallback? onFullscreen;

  @override
  Widget build(BuildContext context) {
    final content = RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xFF1E2127), borderRadius: BorderRadius.circular(radius)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              video ??
                  Center(
                    child: _Initial(name: name, radius: compact ? 24 : 40),
                  ),
              if (showName)
                Positioned(
                  left: 8,
                  bottom: 8,
                  right: 8,
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: 3),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(8)),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white, fontSize: compact ? 10 : 12, fontStyle: italic ? FontStyle.italic : FontStyle.normal),
                      ),
                    ),
                  ),
                ),
              if (onFullscreen != null && video != null)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Material(
                    color: Colors.black54,
                    shape: const CircleBorder(),
                    child: IconButton(
                      iconSize: compact ? 16 : 20,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(),
                      tooltip: tx(en: 'Full screen', pt: 'Tela cheia', es: 'Pantalla completa'),
                      icon: const Icon(Icons.fullscreen_rounded, color: Colors.white),
                      onPressed: onFullscreen,
                    ),
                  ),
                ),
              if (onVolume != null)
                Positioned(
                  top: 8,
                  left: onFullscreen != null && video != null ? (compact ? 40 : 48) : 8,
                  child: Material(
                    color: Colors.black54,
                    shape: const CircleBorder(),
                    child: IconButton(
                      key: const ValueKey('call_tile_volume'),
                      iconSize: compact ? 16 : 20,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(),
                      tooltip: tx(en: 'Volume', pt: 'Volume', es: 'Volumen'),
                      icon: const Icon(Icons.volume_up_rounded, color: Colors.white),
                      onPressed: onVolume,
                    ),
                  ),
                ),
              Positioned(
                top: 8,
                right: 8,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (micOff) const _Badge(icon: Icons.mic_off_rounded),
                    if (deafened) const _Badge(icon: Icons.headset_off_rounded),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (onTap != null || onVolume != null) {
      return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, onSecondaryTap: onVolume, onLongPress: onVolume, child: content);
    }
    return content;
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 4),
    padding: const EdgeInsets.all(5),
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), shape: BoxShape.circle),
    child: Icon(icon, color: AppColors.neonRed, size: 14),
  );
}

class _Initial extends StatelessWidget {
  const _Initial({required this.name, required this.radius});

  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: radius,
    backgroundColor: const Color(0xFF3A4150),
    child: Text(
      name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
      style: TextStyle(color: Colors.white, fontSize: radius * 0.9, fontWeight: FontWeight.bold),
    ),
  );
}

class _CompactBar extends StatelessWidget {
  const _CompactBar({required this.call, required this.contact, required this.controller, this.onExpand});

  final Call call;
  final Contact? contact;
  final CallController controller;
  final VoidCallback? onExpand;

  @override
  Widget build(BuildContext context) => Material(
    key: const ValueKey('call_compact'),
    color: const Color(0xFF0F2A1C),
    child: InkWell(
      onTap: onExpand,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.call_rounded, color: Color(0xFF00E676), size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    contact?.name ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  CallClock(
                    startedAt: call.startedAt,
                    builder: (context, elapsed) => Text(
                      call.phase == CallPhase.active
                          ? '${formatCallDuration(elapsed)} · ${tx(en: 'Tap to return to the call', pt: 'Toque para voltar à chamada', es: 'Toca para volver a la llamada')}'
                          : (call.phase == CallPhase.outgoing
                                ? tx(en: 'Calling…', pt: 'Chamando…', es: 'Llamando…')
                                : tx(en: 'Connecting…', pt: 'Conectando…', es: 'Conectando…')),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
            CallButton(
              key: const ValueKey('call_compact_microphone'),
              tooltip: call.micOff
                  ? tx(en: 'Unmute', pt: 'Ligar microfone', es: 'Activar micrófono')
                  : tx(en: 'Mute', pt: 'Silenciar microfone', es: 'Silenciar micrófono'),
              icon: call.micOff ? Icons.mic_off_rounded : Icons.mic_rounded,
              active: call.micOff,
              size: 40,
              onPressed: call.live ? controller.toggleMicrophone : null,
            ),
            const SizedBox(width: 8),
            CallButton(
              key: const ValueKey('call_compact_hang_up'),
              tooltip: tx(en: 'End call', pt: 'Encerrar chamada', es: 'Finalizar llamada'),
              icon: Icons.call_end_rounded,
              active: true,
              hangUp: true,
              size: 40,
              onPressed: controller.hangUp,
            ),
          ],
        ),
      ),
    ),
  );
}
