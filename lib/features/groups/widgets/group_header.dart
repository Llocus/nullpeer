import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../chat/providers/chat_providers.dart';
import '../models/group_state.dart';
import '../../calls/models/call.dart';
import '../../calls/providers/call_providers.dart';
import '../../calls/providers/group_call_providers.dart';
import '../../calls/widgets/microphone_access.dart';
import 'group_info_dialog.dart';
import 'group_member.dart';

class GroupHeader extends ConsumerWidget {
  const GroupHeader({super.key, required this.groupId, required this.desktop, required this.onBack, required this.onSearch});

  final String groupId;
  final bool desktop;
  final VoidCallback? onBack;
  final VoidCallback onSearch;

  Future<void> _call(BuildContext context, WidgetRef ref, CallKind kind) async {
    final messenger = ScaffoldMessenger.of(context);
    if (ref.read(callControllerProvider) != null || ref.read(groupCallControllerProvider) != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(tx(en: 'You are already on a call.', pt: 'Você já está em uma chamada.', es: 'Ya estás en una llamada.')),
        ),
      );
      return;
    }
    final room = ref.read(groupRoomsProvider)[groupId];
    final controller = ref.read(groupCallControllerProvider.notifier);
    final started = await startWithMicrophone(
      context,
      ref,
      () => room != null ? controller.join(groupId: groupId) : controller.start(groupId, kind),
      microphoneFailed: () => controller.lastMediaError != null,
    );
    if (!started && controller.lastMediaError == null) {
      messenger.showSnackBar(SnackBar(content: Text(endedMessage(CallEndReason.unavailable)), backgroundColor: AppColors.neonRed));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(chatControllerProvider.select((chat) => chat.groups[groupId]));
    final inGroup = ref.watch(chatControllerProvider.select((chat) => chat.inGroup(groupId)));
    final names = [for (final member in (group?.members ?? const <String>[]).take(6)) ref.watch(groupMemberProvider(member)).name];
    final subtitle = group == null
        ? ''
        : !inGroup
        ? tx(en: 'You are no longer in this group', pt: 'Você não faz mais parte deste grupo', es: 'Ya no formas parte de este grupo')
        : names.join(', ') + (group.members.length > names.length ? '…' : '');
    return Container(
      padding: EdgeInsets.symmetric(horizontal: desktop ? 16 : 8, vertical: 8),
      color: AppColors.mainBackground,
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            if (!desktop && onBack != null) ...[
              IconButton(
                key: const ValueKey('chat_back'),
                tooltip: tx(en: 'Back', pt: 'Voltar', es: 'Volver'),
                icon: const Icon(Icons.arrow_back, color: Colors.white, size: 20),
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: onBack,
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: InkWell(
                key: const ValueKey('group_header_info'),
                onTap: group == null ? null : () => showGroupInfoDialog(context, groupId),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    children: [
                      AppAvatar(photo: group?.photoBytes, name: group?.name ?? '', statusBorderColor: AppColors.mainBackground),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              group?.name ?? tx(en: 'Group', pt: 'Grupo', es: 'Grupo'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.search, color: AppColors.textMuted, size: 20),
              tooltip: tx(en: 'Search in chat', pt: 'Pesquisar na conversa', es: 'Buscar en el chat'),
              onPressed: onSearch,
            ),
            if (inGroup && group != null && !group.ended) ...[
              IconButton(
                key: const ValueKey('group_call_voice'),
                tooltip: tx(en: 'Group voice call', pt: 'Chamada de voz em grupo', es: 'Llamada de voz grupal'),
                icon: const Icon(Icons.call, color: AppColors.textMuted, size: 20),
                onPressed: () => _call(context, ref, CallKind.voice),
              ),
              IconButton(
                key: const ValueKey('group_call_video'),
                tooltip: tx(en: 'Group video call', pt: 'Videochamada em grupo', es: 'Videollamada grupal'),
                icon: const Icon(Icons.videocam, color: AppColors.textMuted, size: 20),
                onPressed: () => _call(context, ref, CallKind.video),
              ),
            ],
            IconButton(
              key: const ValueKey('group_info'),
              icon: const Icon(Icons.info_outline, color: AppColors.textMuted, size: 20),
              tooltip: tx(en: 'Group info', pt: 'Dados do grupo', es: 'Información del grupo'),
              onPressed: group == null ? null : () => showGroupInfoDialog(context, groupId),
            ),
          ],
        ),
      ),
    );
  }
}

class GroupNotice extends StatelessWidget {
  const GroupNotice({super.key, required this.group, required this.member});

  final GroupState? group;
  final bool member;

  @override
  Widget build(BuildContext context) {
    final text = group?.ended ?? false
        ? tx(
            en: 'This group has ended. Nobody can send messages.',
            pt: 'Este grupo foi encerrado. Ninguém pode enviar mensagens.',
            es: 'Este grupo terminó. Nadie puede enviar mensajes.',
          )
        : !member
        ? tx(
            en: 'You can no longer send messages to this group.',
            pt: 'Você não pode mais enviar mensagens para este grupo.',
            es: 'Ya no puedes enviar mensajes a este grupo.',
          )
        : tx(en: 'Only admins can send messages.', pt: 'Só administradores podem enviar mensagens.', es: 'Solo los administradores pueden enviar mensajes.');
    return Container(
      key: const ValueKey('group_notice'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: const BoxDecoration(
        color: AppColors.sidePanel,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
      ),
    );
  }
}
