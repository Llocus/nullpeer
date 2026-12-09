import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../chat/providers/chat_providers.dart';
import '../../servers/providers/servers_providers.dart';
import '../models/call.dart';
import '../providers/call_providers.dart';
import '../providers/device_controls.dart';
import '../providers/group_call_providers.dart';

const _connectedGreen = Color(0xFF23A55A);

class DeviceButtons extends ConsumerWidget {
  const DeviceButtons({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controls = ref.watch(deviceControlsProvider);
    final actions = ref.read(deviceActionsProvider);
    final messenger = ScaffoldMessenger.of(context);
    Future<void> camera() async {
      final turningOn = controls.cameraOff;
      if (!await actions.toggleCamera() && turningOn) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(tx(en: 'Could not turn the camera on.', pt: 'Não foi possível ligar a câmera.', es: 'No se pudo activar la cámara.')),
          ),
        );
      }
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _DeviceButton(
          key: const ValueKey('global_mic'),
          icon: controls.micOff ? Icons.mic_off : Icons.mic,
          off: controls.micOff,
          tooltip: controls.micOff
              ? tx(en: 'Unmute', pt: 'Ativar microfone', es: 'Activar micrófono')
              : tx(en: 'Mute', pt: 'Silenciar microfone', es: 'Silenciar micrófono'),
          onPressed: () => unawaited(actions.toggleMicrophone()),
        ),
        _DeviceButton(
          key: const ValueKey('global_headset'),
          icon: controls.deafened ? Icons.headset_off : Icons.headset,
          off: controls.deafened,
          tooltip: controls.deafened ? tx(en: 'Undeafen', pt: 'Ativar áudio', es: 'Activar audio') : tx(en: 'Deafen', pt: 'Desligar áudio', es: 'Apagar audio'),
          onPressed: () => unawaited(actions.toggleDeafened()),
        ),
        _DeviceButton(
          key: const ValueKey('global_camera'),
          icon: controls.cameraOff ? Icons.videocam_off : Icons.videocam,
          off: controls.cameraOff && controls.inSession,
          tooltip: !controls.inSession
              ? tx(en: 'Camera (during calls)', pt: 'Câmera (durante chamadas)', es: 'Cámara (durante llamadas)')
              : controls.cameraOff
              ? tx(en: 'Turn camera on', pt: 'Ligar câmera', es: 'Encender cámara')
              : tx(en: 'Turn camera off', pt: 'Desligar câmera', es: 'Apagar cámara'),
          onPressed: controls.inSession ? () => unawaited(camera()) : null,
        ),
      ],
    );
  }
}

class _DeviceButton extends StatelessWidget {
  const _DeviceButton({super.key, required this.icon, required this.off, required this.tooltip, required this.onPressed});

  final IconData icon;
  final bool off;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    visualDensity: VisualDensity.compact,
    icon: Icon(icon, size: 20, color: off ? AppColors.neonRed : AppColors.textMuted),
    disabledColor: AppColors.textMuted.withValues(alpha: 0.5),
    onPressed: onPressed,
  );
}

class ConnectedStrip extends ConsumerWidget {
  const ConnectedStrip({super.key, this.onOpenChat, this.onOpenServer});

  final ValueChanged<String>? onOpenChat;
  final ValueChanged<String>? onOpenServer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final call = ref.watch(callControllerProvider);
    if (call != null && !call.ringing) return _call(context, ref, call);
    final group = ref.watch(groupCallControllerProvider);
    if (group != null && group.joined) {
      final controller = ref.read(groupCallControllerProvider.notifier);
      return _Strip(
        key: const ValueKey('connected_strip_group'),
        title: group.connectedCount == 0
            ? tx(en: 'Connecting…', pt: 'Conectando…', es: 'Conectando…')
            : tx(en: 'Call connected', pt: 'Ligação conectada', es: 'Llamada conectada'),
        connecting: group.connectedCount == 0,
        subtitle: ref.watch(chatControllerProvider.select((state) => state.groups[group.groupId]?.name)) ?? '',
        onTap: onOpenChat == null ? null : () => onOpenChat!(group.groupId),
        screenSharing: group.screenSharing,
        onScreen: controller.service?.canShareScreen ?? false ? () => unawaited(controller.toggleScreen()) : null,
        onLeave: () => unawaited(controller.leave()),
      );
    }
    final voice = ref.watch(serverVoiceProvider);
    if (voice == null) return const SizedBox.shrink();
    final hub = ref.watch(serversHubProvider);
    final node = ref.watch(serverNodeProvider(voice.serverId));
    final channel = node?.state?.channel(voice.channelId)?.name ?? '';
    final server = hub?.server(voice.serverId)?.name;
    final others = node == null
        ? 0
        : node.voiceIn(voice.channelId).where((presence) => presence.userId != node.myId || presence.deviceId != node.link.deviceId).length;
    final connecting = voice.connected.length < others;
    return _Strip(
      key: const ValueKey('connected_strip_voice'),
      title: connecting ? tx(en: 'Connecting…', pt: 'Conectando…', es: 'Conectando…') : tx(en: 'Voice connected', pt: 'Voz conectada', es: 'Voz conectada'),
      connecting: connecting,
      subtitle: server == null ? channel : '$channel / $server',
      onTap: onOpenServer == null ? null : () => onOpenServer!(voice.serverId),
      screenSharing: voice.screen,
      onScreen: hub?.voice.canShareScreen ?? false ? () => unawaited(hub!.voice.setScreen(!voice.screen)) : null,
      onLeave: () => unawaited(hub?.voice.leave()),
    );
  }

  Widget _call(BuildContext context, WidgetRef ref, Call call) {
    final controller = ref.read(callControllerProvider.notifier);
    final connecting = call.phase != CallPhase.active;
    return _Strip(
      key: const ValueKey('connected_strip_call'),
      title: switch (call.phase) {
        CallPhase.outgoing => tx(en: 'Calling…', pt: 'Chamando…', es: 'Llamando…'),
        CallPhase.active => tx(en: 'Call connected', pt: 'Ligação conectada', es: 'Llamada conectada'),
        _ => tx(en: 'Connecting…', pt: 'Conectando…', es: 'Conectando…'),
      },
      connecting: connecting,
      subtitle: ref.watch(contactProvider(call.peerId))?.name ?? '',
      onTap: onOpenChat == null ? null : () => onOpenChat!(call.peerId),
      screenSharing: call.screenSharing,
      onScreen: call.live && controller.canShareScreen ? () => unawaited(controller.toggleScreen()) : null,
      onLeave: () => unawaited(controller.hangUp()),
    );
  }
}

class _Strip extends StatelessWidget {
  const _Strip({
    super.key,
    required this.title,
    required this.subtitle,
    required this.connecting,
    required this.screenSharing,
    required this.onLeave,
    this.onTap,
    this.onScreen,
  });

  final String title;
  final String subtitle;
  final bool connecting;
  final bool screenSharing;
  final VoidCallback onLeave;
  final VoidCallback? onTap;
  final VoidCallback? onScreen;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
    decoration: const BoxDecoration(
      color: AppColors.serverBackground,
      border: Border(bottom: BorderSide(color: Colors.black54)),
    ),
    child: Row(
      children: [
        Expanded(
          child: InkWell(
            key: const ValueKey('connected_strip_open'),
            onTap: onTap,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: connecting ? AppColors.textSecondary : _connectedGreen),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ),
        if (onScreen != null)
          IconButton(
            key: const ValueKey('connected_strip_screen'),
            tooltip: screenSharing
                ? tx(en: 'Stop sharing the screen', pt: 'Parar de compartilhar a tela', es: 'Dejar de compartir la pantalla')
                : tx(en: 'Share your screen', pt: 'Compartilhar a tela', es: 'Compartir la pantalla'),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
            icon: Icon(screenSharing ? Icons.stop_screen_share : Icons.screen_share, size: 20, color: screenSharing ? _connectedGreen : Colors.white),
            onPressed: onScreen,
          ),
        IconButton(
          key: const ValueKey('connected_strip_leave'),
          tooltip: tx(en: 'Hang up', pt: 'Desligar', es: 'Colgar'),
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          icon: const Icon(Icons.call_end, size: 20, color: AppColors.neonRed),
          onPressed: onLeave,
        ),
      ],
    ),
  );
}
