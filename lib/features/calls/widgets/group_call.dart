import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/platform/desktop_window.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../chat/providers/chat_providers.dart';
import '../../groups/widgets/group_member.dart';
import '../../home/home_navigation.dart';
import '../../home/widgets/account_menus.dart';
import '../models/call.dart';
import '../models/group_call.dart';
import '../providers/group_call_providers.dart';
import 'active_call.dart';
import 'fullscreen_stream.dart';
import 'peer_volume.dart';
import 'incoming_call.dart';
import 'soundboard_panel.dart';

class GroupIncomingLayer extends ConsumerWidget {
  const GroupIncomingLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final call = ref.watch(groupCallControllerProvider);
    if (call == null || !call.ringing) return const SizedBox.shrink();
    final group = ref.watch(chatControllerProvider.select((chat) => chat.groups[call.groupId]));
    final inviter = ref.watch(groupMemberProvider(call.inviter)).name;
    final controller = ref.read(groupCallControllerProvider.notifier);
    return Positioned.fill(
      child: IncomingCallScreen(
        name: group?.name ?? tx(en: 'Group', pt: 'Grupo', es: 'Grupo'),
        photo: group?.photoBytes,
        kind: call.kind,
        subtitle: tx(en: '$inviter is calling the group', pt: '$inviter está chamando o grupo', es: '$inviter está llamando al grupo'),
        onAccept: () {
          ref.read(chatNavigationProvider.notifier).open(call.groupId);
          controller.join();
        },
        onDecline: controller.decline,
      ),
    );
  }
}

class GroupCallBanner extends ConsumerWidget {
  const GroupCallBanner({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final room = ref.watch(groupRoomsProvider)[groupId];
    final call = ref.watch(groupCallControllerProvider);
    if (room == null || (call != null && call.groupId == groupId)) return const SizedBox.shrink();
    final busy = call != null;
    return Material(
      key: const ValueKey('group_call_banner'),
      color: const Color(0xFF0F2A1C),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(room.kind == CallKind.video ? Icons.videocam_rounded : Icons.call_rounded, color: const Color(0xFF00E676), size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                room.people > 1
                    ? tx(
                        en: 'Call in progress · ${room.people} people',
                        pt: 'Chamada em andamento · ${room.people} pessoas',
                        es: 'Llamada en curso · ${room.people} personas',
                      )
                    : tx(en: 'Call in progress', pt: 'Chamada em andamento', es: 'Llamada en curso'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
            FilledButton(
              key: const ValueKey('group_call_join'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF00C853), foregroundColor: Colors.white),
              onPressed: busy ? null : () => ref.read(groupCallControllerProvider.notifier).join(groupId: groupId),
              child: Text(tx(en: 'Join', pt: 'Entrar', es: 'Unirse')),
            ),
          ],
        ),
      ),
    );
  }
}

enum _GroupLayout { grid, spotlight, sidebar }

class GroupCallView extends ConsumerStatefulWidget {
  const GroupCallView({super.key, this.compact = false, this.onOpen, this.onToggleChat});

  final bool compact;
  final VoidCallback? onOpen;
  final VoidCallback? onToggleChat;

  @override
  ConsumerState<GroupCallView> createState() => _GroupCallViewState();
}

class _GroupCallViewState extends ConsumerState<GroupCallView> {
  _GroupLayout _layout = _GroupLayout.grid;
  String? _spotlightKey;
  bool _fullscreen = false;
  bool _showFullscreenControls = false;
  Timer? _controlsTimer;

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

  void _cycleLayout() {
    setState(() {
      _layout = switch (_layout) {
        _GroupLayout.grid => _GroupLayout.spotlight,
        _GroupLayout.spotlight => _GroupLayout.sidebar,
        _GroupLayout.sidebar => _GroupLayout.grid,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final call = ref.watch(groupCallControllerProvider);
    if (call == null || call.ringing) return const SizedBox.shrink();
    final group = ref.watch(chatControllerProvider.select((chat) => chat.groups[call.groupId]));
    final controller = ref.read(groupCallControllerProvider.notifier);
    final service = controller.service;
    if (widget.compact) {
      return Material(
        key: const ValueKey('group_call_compact'),
        color: const Color(0xFF0F2A1C),
        child: InkWell(
          onTap: widget.onOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.groups_rounded, color: Color(0xFF00E676), size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group?.name ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                      ),
                      CallClock(
                        startedAt: call.startedAt,
                        builder: (context, elapsed) => Text(
                          call.startedAt > 0
                              ? '${formatCallDuration(elapsed)} · ${tx(en: '${call.connectedCount + 1} in the call', pt: '${call.connectedCount + 1} na chamada', es: '${call.connectedCount + 1} en la llamada')}'
                              : tx(en: 'Waiting for others to join…', pt: 'Aguardando os outros entrarem…', es: 'Esperando a que entren los demás…'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
                CallButton(
                  key: const ValueKey('group_call_compact_microphone'),
                  tooltip: call.micOff
                      ? tx(en: 'Unmute', pt: 'Ligar microfone', es: 'Activar micrófono')
                      : tx(en: 'Mute', pt: 'Silenciar microfone', es: 'Silenciar micrófono'),
                  icon: call.micOff ? Icons.mic_off_rounded : Icons.mic_rounded,
                  active: call.micOff,
                  size: 40,
                  onPressed: controller.toggleMicrophone,
                ),
                const SizedBox(width: 8),
                CallButton(
                  key: const ValueKey('group_call_compact_leave'),
                  tooltip: tx(en: 'Leave call', pt: 'Sair da chamada', es: 'Salir de la llamada'),
                  icon: Icons.call_end_rounded,
                  active: true,
                  hangUp: true,
                  size: 40,
                  onPressed: controller.leave,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final participants = call.participants.values.toList();
    final own = ref.watch(ownIdentityProvider);

    final volumes = service?.volumes;
    final tilesMap = <String, Widget>{};
    tilesMap['me'] = _Tile(
      key: const ValueKey('group_tile_me'),
      name: tx(en: 'You', pt: 'Você', es: 'Tú'),
      photoName: own.name,
      photo: own.profile.photoBytes,
      micOff: call.micOff,
      video: call.localVideo ? service?.local?.view() : null,
      connecting: false,
      onTap: call.screenSharing ? null : () => setState(() => _spotlightKey = 'me'),
      onFullscreen: call.localVideo && !call.screenSharing
          ? () => openFullscreenStream(
              context,
              video: (_) => service!.local!.view(),
              title: tx(en: 'Your video', pt: 'Seu vídeo', es: 'Tu video'),
            )
          : null,
    );

    for (final participant in participants) {
      tilesMap[participant.key] = Consumer(
        key: ValueKey('group_tile_${participant.key}'),
        builder: (context, ref, _) {
          final member = ref.watch(groupMemberProvider(participant.userId));
          return _Tile(
            name: member.name,
            photoName: member.name,
            photo: member.photo,
            micOff: participant.micOff,
            video: participant.video ? service?.peer(participant.key)?.view(contain: participant.screenSharing) : null,
            connecting: !participant.connected,
            onTap: () => setState(() => _spotlightKey = participant.key),
            onFullscreen: participant.video
                ? () => openFullscreenStream(
                    context,
                    video: (_) => service!.peer(participant.key)!.view(contain: true),
                    title: participant.screenSharing
                        ? tx(en: '${member.name}’s screen', pt: 'Tela de ${member.name}', es: 'Pantalla de ${member.name}')
                        : tx(en: '${member.name}’s video', pt: 'Vídeo de ${member.name}', es: 'Video de ${member.name}'),
                    controls: volumes == null
                        ? null
                        : VolumeSlider(
                            label: participant.screenSharing
                                ? tx(en: 'Stream volume', pt: 'Volume da transmissão', es: 'Volumen de la transmisión')
                                : tx(en: 'Voice volume', pt: 'Volume da voz', es: 'Volumen de la voz'),
                            icon: Icons.volume_up_rounded,
                            volumes: volumes,
                            userId: participant.userId,
                            stream: participant.screenSharing,
                            compact: true,
                          ),
                  )
                : null,
            onVolume: volumes == null
                ? null
                : () => showPeerVolume(context, volumes: volumes, userId: participant.userId, name: member.name, streaming: participant.screenSharing),
          );
        },
      );
    }

    final keys = tilesMap.keys.toList();
    final effectiveSpotlight = _spotlightKey != null && tilesMap.containsKey(_spotlightKey) && !(_spotlightKey == 'me' && call.screenSharing)
        ? _spotlightKey!
        : (keys.firstWhere((k) => k != 'me', orElse: () => 'me'));

    Widget stage;
    if (_layout == _GroupLayout.spotlight) {
      final mainTile = tilesMap[effectiveSpotlight]!;
      final otherKeys = keys.where((k) => k != effectiveSpotlight).toList();
      stage = Padding(
        padding: const EdgeInsets.fromLTRB(8, 48, 8, 90),
        child: Column(
          children: [
            Expanded(child: mainTile),
            if (otherKeys.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 100,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: otherKeys.length,
                  separatorBuilder: (context, index) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => SizedBox(width: 140, child: tilesMap[otherKeys[i]]),
                ),
              ),
            ],
          ],
        ),
      );
    } else if (_layout == _GroupLayout.sidebar) {
      final mainTile = tilesMap[effectiveSpotlight]!;
      final otherKeys = keys.where((k) => k != effectiveSpotlight).toList();
      stage = Padding(
        padding: const EdgeInsets.fromLTRB(8, 48, 8, 90),
        child: Row(
          children: [
            Expanded(flex: 3, child: mainTile),
            if (otherKeys.isNotEmpty) ...[
              const SizedBox(width: 8),
              Expanded(
                flex: 1,
                child: ListView.separated(
                  itemCount: otherKeys.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => SizedBox(height: 110, child: tilesMap[otherKeys[i]]),
                ),
              ),
            ],
          ],
        ),
      );
    } else {
      final allTiles = tilesMap.values.toList();
      stage = LayoutBuilder(
        builder: (context, constraints) {
          final count = allTiles.length;
          final columns = count <= 1
              ? 1
              : count <= 4
              ? 2
              : 3;
          final rows = (count / columns).ceil();
          final ratio = (constraints.maxWidth / columns) / ((constraints.maxHeight - 90).clamp(100, double.infinity) / rows);
          return GridView.count(
            padding: const EdgeInsets.fromLTRB(8, 48, 8, 90),
            crossAxisCount: columns,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: ratio.clamp(0.5, 2.5),
            physics: const NeverScrollableScrollPhysics(),
            children: allTiles,
          );
        },
      );
    }

    if (_fullscreen) {
      stage = GestureDetector(behavior: HitTestBehavior.translucent, onTap: _showControlsTemporarily, child: stage);
    }

    final showBars = !_fullscreen || _showFullscreenControls;

    return Container(
      key: const ValueKey('group_call_view'),
      color: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(child: stage),
          if (showBars)
            Positioned(
              top: 8,
              left: 12,
              right: 12,
              child: Row(
                children: [
                  const Icon(Icons.groups_rounded, color: Colors.white70, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      group?.name ?? '',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ),
                  CallClock(
                    startedAt: call.startedAt,
                    builder: (context, elapsed) => Text(
                      call.startedAt > 0 ? formatCallDuration(elapsed) : tx(en: 'Waiting…', pt: 'Aguardando…', es: 'Esperando…'),
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('group_call_layout'),
                    tooltip: switch (_layout) {
                      _GroupLayout.grid => tx(en: 'Switch to spotlight layout', pt: 'Mudar para layout em destaque', es: 'Cambiar a diseño destacado'),
                      _GroupLayout.spotlight => tx(
                        en: 'Switch to sidebar layout',
                        pt: 'Mudar para layout com barra lateral',
                        es: 'Cambiar a diseño con barra lateral',
                      ),
                      _GroupLayout.sidebar => tx(en: 'Switch to grid layout', pt: 'Mudar para layout em grade', es: 'Cambiar a diseño en cuadrícula'),
                    },
                    icon: Icon(
                      switch (_layout) {
                        _GroupLayout.grid => Icons.grid_view_rounded,
                        _GroupLayout.spotlight => Icons.crop_portrait_rounded,
                        _GroupLayout.sidebar => Icons.view_sidebar_rounded,
                      },
                      color: Colors.white70,
                      size: 20,
                    ),
                    onPressed: _cycleLayout,
                  ),
                  IconButton(
                    key: const ValueKey('group_call_fullscreen'),
                    tooltip: _fullscreen
                        ? tx(en: 'Exit full screen', pt: 'Sair da tela cheia', es: 'Salir de pantalla completa')
                        : tx(en: 'Full screen', pt: 'Tela cheia', es: 'Pantalla completa'),
                    icon: Icon(_fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: Colors.white70, size: 20),
                    onPressed: _toggleFullscreen,
                  ),
                  if (widget.onToggleChat != null)
                    IconButton(
                      key: const ValueKey('group_call_chat'),
                      tooltip: tx(en: 'Show or hide the chat', pt: 'Mostrar ou ocultar a conversa', es: 'Mostrar u ocultar el chat'),
                      icon: const Icon(Icons.chat_bubble_outline_rounded, color: Colors.white70, size: 20),
                      onPressed: widget.onToggleChat,
                    ),
                ],
              ),
            ),
          if (showBars)
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              child: Center(child: _Controls(call: call)),
            ),
        ],
      ),
    );
  }
}

class _Controls extends ConsumerWidget {
  const _Controls({required this.call});

  final GroupCall call;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(groupCallControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    void warn(String text) => messenger.showSnackBar(SnackBar(content: Text(text)));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: const Color(0xFF14171B).withValues(alpha: 0.94), borderRadius: BorderRadius.circular(40)),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CallButton(
              key: const ValueKey('group_call_microphone'),
              tooltip: call.micOff
                  ? tx(en: 'Unmute', pt: 'Ligar microfone', es: 'Activar micrófono')
                  : tx(en: 'Mute', pt: 'Silenciar microfone', es: 'Silenciar micrófono'),
              icon: call.micOff ? Icons.mic_off_rounded : Icons.mic_rounded,
              active: call.micOff,
              size: 52,
              onPressed: controller.toggleMicrophone,
            ),
            const SizedBox(width: 10),
            CallButton(
              key: const ValueKey('group_call_sound'),
              tooltip: call.deafened
                  ? tx(en: 'Turn call sound on', pt: 'Ligar o som da chamada', es: 'Activar el sonido de la llamada')
                  : tx(en: 'Mute call sound', pt: 'Silenciar o som da chamada', es: 'Silenciar el sonido de la llamada'),
              icon: call.deafened ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              active: call.deafened,
              size: 52,
              onPressed: controller.toggleDeafened,
            ),
            const SizedBox(width: 10),
            CallButton(
              key: const ValueKey('group_call_camera'),
              tooltip: call.cameraOff
                  ? tx(en: 'Turn camera on', pt: 'Ligar câmera', es: 'Activar cámara')
                  : tx(en: 'Turn camera off', pt: 'Desligar câmera', es: 'Desactivar cámara'),
              icon: call.cameraOff ? Icons.videocam_off_rounded : Icons.videocam_rounded,
              active: call.cameraOff,
              size: 52,
              onPressed: () async {
                if (!await controller.toggleCamera()) {
                  warn(tx(en: 'Could not turn the camera on.', pt: 'Não foi possível ligar a câmera.', es: 'No se pudo activar la cámara.'));
                }
              },
            ),
            if (controller.service?.canShareScreen ?? false) ...[
              const SizedBox(width: 10),
              CallButton(
                key: const ValueKey('group_call_screen'),
                tooltip: call.screenSharing
                    ? tx(en: 'Stop sharing screen', pt: 'Parar de compartilhar a tela', es: 'Dejar de compartir pantalla')
                    : tx(en: 'Share screen', pt: 'Compartilhar tela', es: 'Compartir pantalla'),
                icon: call.screenSharing ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded,
                active: call.screenSharing,
                size: 52,
                onPressed: () async {
                  if (!await controller.toggleScreen() && !call.screenSharing) {
                    warn(
                      tx(
                        en: 'Screen sharing was not started.',
                        pt: 'O compartilhamento de tela não começou.',
                        es: 'No se inició el uso compartido de pantalla.',
                      ),
                    );
                  }
                },
              ),
            ],
            const SizedBox(width: 10),
            SoundboardButton(size: 52, deafened: call.deafened, enabled: call.joined),
            const SizedBox(width: 18),
            CallButton(
              key: const ValueKey('group_call_leave'),
              tooltip: tx(en: 'Leave call', pt: 'Sair da chamada', es: 'Salir de la llamada'),
              icon: Icons.call_end_rounded,
              active: true,
              hangUp: true,
              size: 60,
              onPressed: controller.leave,
            ),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.name,
    required this.photoName,
    required this.photo,
    required this.micOff,
    required this.video,
    required this.connecting,
    this.onTap,
    this.onFullscreen,
    this.onVolume,
  });

  final VoidCallback? onVolume;
  final String name;
  final String photoName;
  final Uint8List? photo;
  final bool micOff;
  final Widget? video;
  final bool connecting;
  final VoidCallback? onTap;
  final VoidCallback? onFullscreen;

  @override
  Widget build(BuildContext context) {
    final content = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        color: const Color(0xFF1B1F24),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ?video,
            if (video == null)
              Center(
                child: AppAvatar(photo: photo, name: photoName, radius: 34),
              ),
            if (connecting)
              Container(
                color: Colors.black45,
                alignment: Alignment.center,
                child: Text(
                  tx(en: 'Connecting…', pt: 'Conectando…', es: 'Conectando…'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
            if (video != null && onFullscreen != null)
              Positioned(
                top: 6,
                left: 6,
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: IconButton(
                    iconSize: 18,
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(),
                    tooltip: tx(en: 'Full screen', pt: 'Tela cheia', es: 'Pantalla completa'),
                    icon: const Icon(Icons.fullscreen_rounded, color: Colors.white),
                    onPressed: onFullscreen,
                  ),
                ),
              ),
            if (onVolume != null)
              Positioned(
                top: 6,
                left: video != null && onFullscreen != null ? 40 : 6,
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: IconButton(
                    key: const ValueKey('group_tile_volume'),
                    iconSize: 18,
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(),
                    tooltip: tx(en: 'Volume', pt: 'Volume', es: 'Volumen'),
                    icon: const Icon(Icons.volume_up_rounded, color: Colors.white),
                    onPressed: onVolume,
                  ),
                ),
              ),
            Positioned(
              left: 8,
              bottom: 8,
              right: 8,
              child: Row(
                children: [
                  if (micOff) const Icon(Icons.mic_off_rounded, color: AppColors.neonRed, size: 16),
                  if (micOff) const SizedBox(width: 4),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (onTap != null || onVolume != null) {
      return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, onSecondaryTap: onVolume, onLongPress: onVolume, child: content);
    }
    return content;
  }
}
