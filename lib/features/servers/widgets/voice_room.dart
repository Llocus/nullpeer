import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../activities/providers/activity_providers.dart';
import '../../activities/services/activity_service.dart';
import '../../activities/widgets/activity_card.dart';
import '../../activities/widgets/activity_panel.dart';
import '../../calls/providers/device_controls.dart';
import '../../calls/widgets/fullscreen_stream.dart';
import '../../calls/widgets/peer_volume.dart';
import '../../calls/widgets/microphone_access.dart';
import '../../chat/models/message_content.dart';
import '../models/server.dart';
import '../protocol/certificate.dart';
import '../protocol/server_state.dart';
import '../providers/servers_providers.dart';
import '../services/server_node.dart';
import '../../calls/widgets/soundboard_panel.dart';
import '../services/server_voice.dart';
import 'member_avatar.dart';
import 'server_admin.dart';

String voiceJoinError(VoiceJoinError error) => switch (error) {
  VoiceJoinError.busy => tx(
    en: 'Finish your current call before joining a voice room.',
    pt: 'Termine a chamada atual antes de entrar numa sala de voz.',
    es: 'Termina la llamada actual antes de entrar en una sala de voz.',
  ),
  VoiceJoinError.full => tx(
    en: 'This room is full (up to ${ServerVoice.maxParticipants} people).',
    pt: 'Esta sala está cheia (até ${ServerVoice.maxParticipants} pessoas).',
    es: 'Esta sala está llena (hasta ${ServerVoice.maxParticipants} personas).',
  ),
  VoiceJoinError.noAccess => tx(en: 'You cannot enter this room.', pt: 'Você não pode entrar nesta sala.', es: 'No puedes entrar en esta sala.'),
  VoiceJoinError.media => tx(
    en: 'Could not open the microphone. Check the permission and try again.',
    pt: 'Não foi possível abrir o microfone. Verifique a permissão e tente de novo.',
    es: 'No se pudo abrir el micrófono. Revisa el permiso e inténtalo de nuevo.',
  ),
  VoiceJoinError.missing => tx(en: 'This room no longer exists.', pt: 'Esta sala não existe mais.', es: 'Esta sala ya no existe.'),
};

Future<bool> joinVoice(BuildContext context, WidgetRef ref, String serverId, String channelId) async {
  final hub = ref.read(serversHubProvider);
  if (hub == null) return false;
  final messenger = ScaffoldMessenger.of(context);
  VoiceJoinError? error;
  await startWithMicrophone(context, ref, () async {
    error = await hub.voice.join(serverId, channelId);
    return error == null;
  }, microphoneFailed: () => error == VoiceJoinError.media);
  final failure = error;
  if (failure != null && failure != VoiceJoinError.media) {
    messenger.showSnackBar(SnackBar(content: Text(voiceJoinError(failure)), backgroundColor: AppColors.neonRed));
  }
  return failure == null;
}

class VoiceParticipantList extends ConsumerWidget {
  const VoiceParticipantList({super.key, required this.serverId, required this.channelId});

  final String serverId;
  final String channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final node = ref.watch(serverNodeProvider(serverId));
    if (node == null) return const SizedBox.shrink();
    final people = node.voiceIn(channelId);
    if (people.isEmpty) return const SizedBox.shrink();
    final aliases = ref.watch(memberAliasesProvider);
    final session = ref.watch(serverVoiceProvider);
    final speaking = session != null && session.serverId == serverId && session.channelId == channelId ? session.speaking : const <String>{};
    return Padding(
      padding: const EdgeInsets.only(left: 36, right: 8, bottom: 4),
      child: Column(
        children: [
          for (final presence in people)
            InkWell(
              key: ValueKey('voice_member_${presence.key}'),
              borderRadius: BorderRadius.circular(4),
              onTap: () => showMemberProfile(context, serverId, presence.userId),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    MemberAvatar(
                      userId: presence.userId,
                      name: memberLook(node, presence.userId, aliases).name,
                      size: 22,
                      photo: memberLook(node, presence.userId, aliases).photo,
                      speaking: speaking.contains(presence.key),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        memberLook(node, presence.userId, aliases).name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: speaking.contains(presence.key)
                            ? TextStyle(color: AppColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w600)
                            : TextStyle(color: AppColors.textSecondary, fontSize: 13),
                      ),
                    ),
                    if (presence.camera || presence.screen) Icon(Icons.videocam_rounded, size: 14, color: AppColors.textMuted),
                    if (presence.micOff) const Icon(Icons.mic_off_rounded, size: 14, color: AppColors.neonRed),
                    if (presence.deafened) const Icon(Icons.headset_off_rounded, size: 14, color: AppColors.neonRed),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.active = false,
    this.off = false,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool active;
  final bool off;
  final bool danger;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Material(
      color: danger ? AppColors.neonRed : (active ? AppColors.textPrimary : const Color(0xFF2B2F36)),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Icon(
            icon,
            size: 22,
            color: danger
                ? AppColors.textPrimary
                : active
                ? Colors.black
                : off
                ? AppColors.neonRed
                : (onPressed == null ? AppColors.ink(0.38) : AppColors.textPrimary),
          ),
        ),
      ),
    ),
  );
}

List<Widget> voiceControls(
  BuildContext context,
  WidgetRef ref,
  VoiceSession session, {
  bool compact = false,
  VoidCallback? onActivity,
  bool activityRunning = false,
  VoidCallback? onInvite,
}) {
  final voice = ref.read(serversHubProvider)?.voice;
  if (voice == null) return const [];
  final actions = ref.read(deviceActionsProvider);
  final messenger = ScaffoldMessenger.of(context);
  Future<void> video(bool screen) async {
    final turningOn = screen ? !session.screen : !session.camera;
    final done = screen ? await voice.setScreen(turningOn) : await actions.toggleCamera();
    if (!done && turningOn) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            screen
                ? tx(en: 'Could not share the screen.', pt: 'Não foi possível compartilhar a tela.', es: 'No se pudo compartir la pantalla.')
                : tx(
                    en: 'Could not open the camera. Check that it exists and the app has permission.',
                    pt: 'Não foi possível abrir a câmera. Confira se ela existe e se o app tem permissão.',
                    es: 'No se pudo abrir la cámara. Comprueba que existe y que la app tiene permiso.',
                  ),
          ),
        ),
      );
    }
  }

  return [
    _ControlButton(
      key: const ValueKey('voice_mic'),
      icon: session.micOff ? Icons.mic_off : Icons.mic,
      label: session.micOff
          ? tx(en: 'Unmute', pt: 'Ativar microfone', es: 'Activar micrófono')
          : tx(en: 'Mute', pt: 'Silenciar microfone', es: 'Silenciar micrófono'),
      off: session.micOff,
      onPressed: () => unawaited(actions.toggleMicrophone()),
    ),
    _ControlButton(
      key: const ValueKey('voice_deafen'),
      icon: session.deafened ? Icons.headset_off : Icons.headset,
      label: session.deafened ? tx(en: 'Undeafen', pt: 'Ativar áudio', es: 'Activar audio') : tx(en: 'Deafen', pt: 'Desligar áudio', es: 'Apagar audio'),
      off: session.deafened,
      onPressed: () => unawaited(actions.toggleDeafened()),
    ),
    if (!compact) ...[
      _ControlButton(
        key: const ValueKey('voice_camera'),
        icon: session.camera ? Icons.videocam : Icons.videocam_off,
        label: session.camera
            ? tx(en: 'Turn camera off', pt: 'Desligar câmera', es: 'Apagar cámara')
            : tx(en: 'Turn camera on', pt: 'Ligar câmera', es: 'Encender cámara'),
        active: session.camera,
        onPressed: () => unawaited(video(false)),
      ),
      if (voice.canShareScreen)
        _ControlButton(
          key: const ValueKey('voice_screen'),
          icon: session.screen ? Icons.stop_screen_share : Icons.screen_share,
          label: session.screen
              ? tx(en: 'Stop sharing the screen', pt: 'Parar de compartilhar a tela', es: 'Dejar de compartir la pantalla')
              : tx(en: 'Share your screen', pt: 'Compartilhar a tela', es: 'Compartir la pantalla'),
          active: session.screen,
          onPressed: () => unawaited(video(true)),
        ),
      _ControlButton(
        key: const ValueKey('voice_activity'),
        icon: Icons.extension,
        label: activityRunning
            ? tx(en: 'There is already an activity in the room', pt: 'Já há uma atividade na sala', es: 'Ya hay una actividad en la sala')
            : tx(en: 'Activities', pt: 'Atividades', es: 'Actividades'),
        active: activityRunning,
        onPressed: activityRunning ? null : onActivity,
      ),
      _ControlButton(
        key: const ValueKey('voice_invite'),
        icon: Icons.person_add_alt_1,
        label: tx(en: 'Invite to the server', pt: 'Convidar para o servidor', es: 'Invitar al servidor'),
        onPressed: onInvite,
      ),
    ],
    _ControlButton(
      key: const ValueKey('voice_soundboard'),
      icon: Icons.library_music_rounded,
      label: tx(en: 'Soundboard', pt: 'Painel de sons', es: 'Panel de sonidos'),
      onPressed: () => unawaited(showSoundboard(context, deafened: session.deafened)),
    ),
    _ControlButton(
      key: const ValueKey('voice_leave'),
      icon: Icons.call_end,
      label: tx(en: 'Disconnect from voice', pt: 'Desconectar da voz', es: 'Desconectar de la voz'),
      danger: true,
      onPressed: () => unawaited(voice.leave()),
    ),
  ];
}

class VoiceConnectedBar extends ConsumerWidget {
  const VoiceConnectedBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(serverVoiceProvider);
    final node = session == null ? null : ref.watch(serverNodeProvider(session.serverId));
    if (session == null || node == null) return const SizedBox.shrink();
    final channel = node.state?.channel(session.channelId);
    final others = node.voiceIn(session.channelId).where((presence) => presence.userId != node.myId || presence.deviceId != node.link.deviceId).length;
    final connecting = session.connected.length < others;
    return Container(
      key: const ValueKey('voice_connected_bar'),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.serverBackground,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Icon(Icons.graphic_eq_rounded, color: connecting ? const Color(0xFFFAA61A) : const Color(0xFF3BA55D), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  connecting
                      ? tx(en: 'Connecting…', pt: 'Conectando…', es: 'Conectando…')
                      : tx(en: 'Voice connected', pt: 'Voz conectada', es: 'Voz conectada'),
                  style: TextStyle(color: connecting ? const Color(0xFFFAA61A) : const Color(0xFF3BA55D), fontWeight: FontWeight.w700, fontSize: 13),
                ),
                Text(
                  channel?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          for (final control in voiceControls(context, ref, session, compact: true))
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Transform.scale(scale: 0.8, child: control),
            ),
        ],
      ),
    );
  }
}

class VoiceRoomView extends ConsumerStatefulWidget {
  const VoiceRoomView({super.key, required this.serverId, required this.channelId, this.onInvite});

  final String serverId;
  final String channelId;
  final VoidCallback? onInvite;

  @override
  ConsumerState<VoiceRoomView> createState() => _VoiceRoomViewState();
}

class _VoiceRoomViewState extends ConsumerState<VoiceRoomView> {
  String? _pinned;
  String? _selectedActivityId;
  final Set<String> _dismissedActivities = {};
  final Set<String> _watchingScreen = {};

  Widget _convitePraAssistir(VoicePresence presence, String name, ServerVoice voice) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.screen_share, size: 36, color: AppColors.ink(0.7)),
            const SizedBox(height: 8),
            Text(
              tx(en: '$name is sharing their screen', pt: '$name está transmitindo a tela', es: '$name está compartiendo la pantalla'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.ink(0.7)),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              key: ValueKey('srv_assistir_${presence.key}'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF23A55A),
                foregroundColor: AppColors.textPrimary,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () {
                setState(() => _watchingScreen.add(presence.key));
                voice.onSound?.call('sounds/voice_watch_start.mp3');
              },
              icon: const Icon(Icons.visibility, size: 16),
              label: Text(tx(en: 'Watch', pt: 'Assistir', es: 'Ver')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startActivity(ServerNode node) async {
    final messenger = ScaffoldMessenger.of(context);
    final choice = await pickActivity(context);
    if (choice == null || !mounted) return;
    final conversation = ServerNode.activityConversation(widget.serverId, widget.channelId);
    final session = await ref.read(activityControllerProvider.notifier).open(conversation, choice.$1, language: choice.$2);
    if (session == null) return;
    final posted = await node.send(
      widget.channelId,
      content: ActivityContent(id: session.id, kind: choice.$1.name, language: choice.$2),
    );
    if (posted == null) {
      await ref.read(activityControllerProvider.notifier).leave(session.id);
      messenger.showSnackBar(
        SnackBar(
          content: Text(tx(en: 'Could not start the activity.', pt: 'Não foi possível iniciar a atividade.', es: 'No se pudo iniciar la actividad.')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final node = ref.watch(serverNodeProvider(widget.serverId));
    final session = ref.watch(serverVoiceProvider);
    final voice = ref.watch(serversHubProvider)?.voice;
    if (node == null || voice == null) return const SizedBox.shrink();
    final inside = session != null && session.serverId == widget.serverId && session.channelId == widget.channelId;
    final aliases = ref.watch(memberAliasesProvider);
    final people = node.voiceIn(widget.channelId);
    final activities = ref.watch(activityControllerProvider);
    final roomActivities = node.roomActivities(widget.channelId);
    final activeRoomActivities = roomActivities
        .where((a) => roomActivityRunning(activities[a.activity!.id], mine: a.author == node.myId) && !_dismissedActivities.contains(a.activity!.id))
        .toList();
    final running = activeRoomActivities.isNotEmpty;
    final selectedActivity =
        activeRoomActivities.where((a) => a.activity!.id == _selectedActivityId).firstOrNull ??
        activeRoomActivities.where((a) => activities[a.activity!.id]?.players.contains(node.myId) ?? false).firstOrNull ??
        activeRoomActivities.lastOrNull;
    final activitySession = selectedActivity == null ? null : activities[selectedActivity.activity!.id];
    return ColoredBox(
      key: const ValueKey('voice_room'),
      color: const Color(0xFF0B0D10),
      child: Column(
        children: [
          Expanded(
            child: inside
                ? _room(node, session, voice, people, aliases, selectedActivity, activitySession, activeRoomActivities)
                : _lobby(node, people, aliases),
          ),
          if (inside)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: voiceControls(
                    context,
                    ref,
                    session,
                    onActivity: () => unawaited(_startActivity(node)),
                    activityRunning: running && people.length < 4,
                    onInvite: widget.onInvite,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _closeActivity(ServerNode node, ServerMessage message) async {
    final id = message.activity!.id;
    setState(() {
      _dismissedActivities.add(id);
      if (_selectedActivityId == id) _selectedActivityId = null;
    });
    await ref.read(activityControllerProvider.notifier).leave(id);
  }

  Widget _lobby(ServerNode node, List<VoicePresence> people, Map<String, String> aliases) {
    final channel = node.state?.channel(widget.channelId);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.volume_up, size: 56, color: AppColors.textSecondary),
            const SizedBox(height: 10),
            Text(
              channel?.name ?? '',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              people.isEmpty
                  ? tx(en: 'Nobody in the room yet.', pt: 'Ninguém na sala ainda.', es: 'Nadie en la sala todavía.')
                  : tx(
                      en: '${people.length} of ${ServerVoice.maxParticipants} people in the room.',
                      pt: '${people.length} de ${ServerVoice.maxParticipants} pessoas na sala.',
                      es: '${people.length} de ${ServerVoice.maxParticipants} personas en la sala.',
                    ),
              style: TextStyle(color: AppColors.textSecondary),
            ),
            if (people.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final presence in people)
                    Tooltip(
                      message: memberLook(node, presence.userId, aliases).name,
                      child: MemberAvatar(
                        userId: presence.userId,
                        name: memberLook(node, presence.userId, aliases).name,
                        size: 40,
                        photo: memberLook(node, presence.userId, aliases).photo,
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            FilledButton.icon(
              key: const ValueKey('voice_join'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF23A55A), foregroundColor: AppColors.textPrimary, minimumSize: const Size(0, 46)),
              onPressed: node.synced ? () => joinVoice(context, ref, widget.serverId, widget.channelId) : null,
              icon: const Icon(Icons.call),
              label: Text(tx(en: 'Join the room', pt: 'Entrar na sala', es: 'Entrar en la sala')),
            ),
            const SizedBox(height: 10),
            Text(
              tx(
                en: 'Voice goes straight between the people in the room, encrypted.',
                pt: 'A voz vai direto entre as pessoas da sala, criptografada.',
                es: 'La voz va directo entre las personas de la sala, cifrada.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _room(
    ServerNode node,
    VoiceSession session,
    ServerVoice voice,
    List<VoicePresence> people,
    Map<String, String> aliases,
    ServerMessage? activity,
    ActivitySession? activitySession,
    List<ServerMessage>? allActivities,
  ) {
    final me = '${node.myId}|${node.link.deviceId}';
    Widget tile(VoicePresence presence, {double avatar = 84, bool small = false}) {
      final look = memberLook(node, presence.userId, aliases);
      final mine = presence.key == me;
      final watching = _watchingScreen.contains(presence.key);
      final isScreen = presence.screen && !mine;
      final showInvite = isScreen && !watching;
      final hasVideo = (mine && (session.camera || session.screen)) || (!mine && (presence.camera || (presence.screen && watching)));
      final ownScreen = mine && session.screen;
      final label = mine ? tx(en: 'You', pt: 'Você', es: 'Tú') : look.name;
      final caption = presence.screen ? tx(en: '$label · screen', pt: '$label · tela', es: '$label · pantalla') : label;

      return _VoiceTile(
        key: ValueKey('voice_tile_${presence.key}'),
        serverId: widget.serverId,
        channelId: widget.channelId,
        presence: presence,
        name: look.name,
        label: label,
        photo: look.photo,
        video: mine
            ? ((session.camera || session.screen) ? voice.local?.view() : null)
            : (showInvite
                  ? _convitePraAssistir(presence, look.name, voice)
                  : ((presence.camera || (presence.screen && watching)) ? voice.peer(presence.key)?.view(contain: presence.screen) : null)),
        connecting: !mine && !session.connected.contains(presence.key),
        speaking: session.speaking.contains(presence.key),
        pinned: _pinned == presence.key && !ownScreen,
        isMe: mine,
        avatar: avatar,
        small: small,
        hasVideo: hasVideo,
        isWatchingScreen: watching,
        onStopWatching: () {
          setState(() => _watchingScreen.remove(presence.key));
          voice.onSound?.call('sounds/voice_watch_end.mp3');
        },
        onFullscreen: hasVideo && !ownScreen
            ? () => openFullscreenStream(
                context,
                video: (_) => mine ? voice.local!.view() : voice.peer(presence.key)!.view(contain: presence.screen),
                title: caption,
                controls: mine
                    ? null
                    : VolumeSlider(
                        label: presence.screen
                            ? tx(en: 'Stream volume', pt: 'Volume da transmissão', es: 'Volumen de la transmisión')
                            : tx(en: 'Voice volume', pt: 'Volume da voz', es: 'Volumen de la voz'),
                        icon: Icons.volume_up_rounded,
                        volumes: voice.volumes,
                        userId: presence.userId,
                        stream: presence.screen,
                        compact: true,
                      ),
              )
            : null,
        onTap: ownScreen ? null : () => setState(() => _pinned = _pinned == presence.key ? null : presence.key),
      );
    }

    if (activity != null) {
      final content = activity.activity!;
      final hostName = memberLook(node, activity.author, aliases).name;
      final Widget activeCenter = activitySession == null || activitySession.status == ActivityStatus.joining
          ? Center(
              child: ActivityConversation(
                conversation: ServerNode.activityConversation(widget.serverId, widget.channelId),
                child: ActivityCard(content: content, host: activity.author, mine: activity.author == node.myId, hostName: hostName),
              ),
            )
          : ActivityPanel(id: content.id, embedded: true, nameOf: (user) => memberLook(node, user, aliases).name);

      final Widget center = allActivities != null && allActivities.isNotEmpty
          ? Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    children: [
                      for (final act in allActivities) ...[
                        InputChip(
                          key: ValueKey('activity_tab_${act.activity!.id}'),
                          selected: act.activity!.id == activity.activity!.id,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => _selectedActivityId = act.activity!.id),
                          onDeleted: () => unawaited(_closeActivity(node, act)),
                          deleteIcon: const Icon(Icons.close, size: 16),
                          deleteButtonTooltipMessage: act.author == node.myId
                              ? tx(en: 'End the activity', pt: 'Encerrar a atividade', es: 'Terminar la actividad')
                              : tx(en: 'Leave the activity', pt: 'Sair da atividade', es: 'Salir de la actividad'),
                          avatar: Icon(activityIcon(act.activity!.kind), size: 16),
                          label: Text(
                            '${ActivityContent.activityName(act.activity!.kind)} (${memberLook(node, act.author, aliases).name})',
                            style: const TextStyle(fontSize: 12),
                          ),
                          backgroundColor: AppColors.surfaceElevated,
                          selectedColor: AppColors.neonCyan.withValues(alpha: 0.25),
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (people.length >= 4)
                        IconButton(
                          key: const ValueKey('voice_new_activity_button'),
                          icon: Icon(Icons.add, size: 20, color: AppColors.neonCyan),
                          tooltip: tx(en: 'Start another activity', pt: 'Iniciar outra atividade', es: 'Iniciar otra actividad'),
                          onPressed: () => unawaited(_startActivity(node)),
                        ),
                    ],
                  ),
                ),
                Expanded(child: activeCenter),
              ],
            )
          : activeCenter;

      return _withStrip(Padding(padding: const EdgeInsets.all(8), child: center), [for (final presence in people) tile(presence, avatar: 40, small: true)]);
    }
    final ownScreen = session.screen ? me : null;
    final spotlight =
        people.where((presence) => presence.key == _pinned && presence.key != ownScreen).firstOrNull ??
        people.where((presence) => presence.screen && presence.key != me).firstOrNull;
    if (spotlight != null && people.length > 1) {
      return _withStrip(Padding(padding: const EdgeInsets.all(8), child: tile(spotlight, avatar: 120)), [
        for (final presence in people)
          if (presence.key != spotlight.key) tile(presence, avatar: 40, small: true),
      ]);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = people.length;
        final wide = count <= 1 ? 1 : (count <= 4 ? 2 : (count <= 9 ? 3 : 4));
        final columns = constraints.maxWidth < 600 ? (count <= 2 ? 1 : 2) : wide;
        return GridView.count(
          key: const ValueKey('voice_grid'),
          padding: const EdgeInsets.all(8),
          crossAxisCount: columns,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 16 / 9,
          children: [for (final presence in people) tile(presence)],
        );
      },
    );
  }

  Widget _withStrip(Widget main, List<Widget> others) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth > constraints.maxHeight;
      final strip = wide
          ? SizedBox(
              width: 190,
              child: ListView(
                padding: const EdgeInsets.all(6),
                children: [
                  for (final item in others)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: AspectRatio(aspectRatio: 16 / 9, child: item),
                    ),
                ],
              ),
            )
          : SizedBox(
              height: 100,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(6),
                children: [
                  for (final item in others)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: AspectRatio(aspectRatio: 16 / 9, child: item),
                    ),
                ],
              ),
            );
      return wide
          ? Row(
              children: [
                Expanded(child: main),
                if (others.isNotEmpty) strip,
              ],
            )
          : Column(
              children: [
                Expanded(child: main),
                if (others.isNotEmpty) strip,
              ],
            );
    },
  );
}

class _VoiceTile extends ConsumerWidget {
  const _VoiceTile({
    super.key,
    required this.serverId,
    required this.channelId,
    required this.presence,
    required this.name,
    required this.label,
    required this.photo,
    required this.video,
    required this.connecting,
    required this.speaking,
    required this.pinned,
    required this.isMe,
    required this.avatar,
    required this.small,
    required this.onTap,
    this.hasVideo = false,
    this.isWatchingScreen = false,
    this.onStopWatching,
    this.onFullscreen,
  });

  final String serverId;
  final String channelId;
  final VoicePresence presence;
  final String name;
  final String label;
  final Uint8List? photo;
  final Widget? video;
  final bool connecting;
  final bool speaking;
  final bool pinned;
  final bool isMe;
  final double avatar;
  final bool small;
  final VoidCallback? onTap;
  final bool hasVideo;
  final bool isWatchingScreen;
  final VoidCallback? onStopWatching;
  final VoidCallback? onFullscreen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final caption = presence.screen ? tx(en: '$label · screen', pt: '$label · tela', es: '$label · pantalla') : label;
    return Semantics(
      container: true,
      label: [
        caption,
        if (speaking) tx(en: 'speaking', pt: 'falando', es: 'hablando'),
        if (presence.deafened)
          tx(en: 'deafened', pt: 'com o áudio desligado', es: 'con el audio apagado')
        else if (presence.micOff)
          tx(en: 'muted', pt: 'com o microfone desligado', es: 'con el micrófono apagado'),
      ].join(', '),
      child: GestureDetector(
        onTap: onTap,
        onLongPress: () => showMemberProfile(context, serverId, presence.userId),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: AppColors.forId(presence.userId).withValues(alpha: 0.25),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: speaking ? const Color(0xFF23A55A) : (pinned ? AppColors.ink(0.24) : Colors.transparent), width: 3),
            boxShadow: speaking ? const [BoxShadow(color: Color(0x6623A55A), blurRadius: 12, spreadRadius: 1)] : null,
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              video ??
                  Center(
                    child: MemberAvatar(userId: presence.userId, name: name, size: avatar, photo: photo, speaking: speaking),
                  ),
              Positioned(
                left: 8,
                bottom: 6,
                right: 8,
                child: Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                        child: Text(
                          caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: speaking ? AppColors.textPrimary : AppColors.ink(0.7),
                            fontSize: small ? 11 : 13,
                            fontWeight: speaking ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (presence.deafened || presence.micOff)
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                        child: Icon(presence.deafened ? Icons.headset_off : Icons.mic_off, size: small ? 12 : 16, color: AppColors.neonRed),
                      ),
                    if (connecting)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.textPrimary.withValues(alpha: 0.7)),
                        ),
                      ),
                  ],
                ),
              ),
              Positioned(
                top: 6,
                right: 6,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isWatchingScreen && onStopWatching != null)
                      Container(
                        margin: const EdgeInsets.only(right: 4),
                        decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                        child: IconButton(
                          key: ValueKey('srv_parar_assistir_${presence.key}'),
                          icon: Icon(Icons.visibility_off, size: 16, color: AppColors.ink(0.7)),
                          tooltip: tx(en: 'Stop watching', pt: 'Parar de assistir', es: 'Dejar de ver'),
                          onPressed: onStopWatching,
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        ),
                      ),
                    if (hasVideo && onFullscreen != null)
                      Container(
                        margin: const EdgeInsets.only(right: 4),
                        decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                        child: IconButton(
                          key: ValueKey('voice_tile_fullscreen_${presence.key}'),
                          icon: Icon(Icons.fullscreen, size: 18, color: AppColors.ink(0.7)),
                          tooltip: tx(en: 'Full screen', pt: 'Tela cheia', es: 'Pantalla completa'),
                          onPressed: onFullscreen,
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        ),
                      ),
                    if (!isMe && !small)
                      IconButton(
                        key: ValueKey('voice_tile_settings_${presence.key}'),
                        icon: Icon(Icons.more_vert_rounded, color: AppColors.textPrimary, size: 18),
                        style: IconButton.styleFrom(backgroundColor: Colors.black54, minimumSize: const Size(28, 28), padding: EdgeInsets.zero),
                        tooltip: tx(en: 'User volume & actions', pt: 'Volume e ações do usuário', es: 'Volumen y acciones de usuario'),
                        onPressed: () => _openMemberVoiceSettings(context, ref, serverId, channelId, presence, name),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void _openMemberVoiceSettings(BuildContext context, WidgetRef ref, String serverId, String channelId, VoicePresence presence, String name) {
  final node = ref.read(serverNodeProvider(serverId));
  final voice = ref.read(serversHubProvider)?.voice;
  if (node == null || voice == null) return;
  final canModerate = (node.can(Permission.moveVoice) && node.outranks(presence.userId)) || node.roleOf(node.myId) == ServerRole.owner;
  final otherChannels = (node.state?.channels ?? const <ServerChannel>[]).where((c) => c.kind == ChannelKind.voice && c.id != channelId).toList();

  showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Row(
          children: [
            MemberAvatar(userId: presence.userId, name: name, size: 36, photo: node.memberOf(presence.userId)?.photoBytes),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 18),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            VolumeSlider(
              key: ValueKey('voice_member_volume_${presence.key}'),
              label: tx(en: 'Voice volume', pt: 'Volume da voz', es: 'Volumen de la voz'),
              icon: Icons.mic_rounded,
              volumes: voice.volumes,
              userId: presence.userId,
              stream: false,
            ),
            if (presence.screen)
              VolumeSlider(
                key: ValueKey('voice_member_stream_volume_${presence.key}'),
                label: tx(en: 'Stream volume', pt: 'Volume da transmissão', es: 'Volumen de la transmisión'),
                icon: Icons.screen_share_rounded,
                volumes: voice.volumes,
                userId: presence.userId,
                stream: true,
              ),
            if (canModerate) ...[
              Divider(color: AppColors.border, height: 24),
              Text(
                tx(en: 'Moderation', pt: 'Moderação', es: 'Moderación'),
                style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.neonRed, minimumSize: const Size.fromHeight(38)),
                icon: const Icon(Icons.phone_missed_rounded, size: 18),
                label: Text(tx(en: 'Disconnect from voice', pt: 'Desconectar da voz', es: 'Desconectar de la voz')),
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(node.moderateVoice(presence.userId, deviceId: presence.deviceId));
                },
              ),
              if (otherChannels.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  tx(en: 'Move to room', pt: 'Mover para sala', es: 'Mover a sala'),
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                const SizedBox(height: 6),
                for (final ch in otherChannels)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: BorderSide(color: AppColors.border),
                        minimumSize: const Size.fromHeight(36),
                      ),
                      icon: Icon(Icons.volume_up_rounded, size: 16, color: AppColors.neonCyan),
                      label: Text(ch.name),
                      onPressed: () {
                        Navigator.of(context).pop();
                        unawaited(node.moderateVoice(presence.userId, targetChannel: ch.id, deviceId: presence.deviceId));
                      },
                    ),
                  ),
              ],
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tx(en: 'Close', pt: 'Fechar', es: 'Cerrar')),
          ),
        ],
      ),
    ),
  );
}

bool roomActivityRunning(ActivitySession? session, {required bool mine}) => session == null ? !mine : session.status != ActivityStatus.ended;
