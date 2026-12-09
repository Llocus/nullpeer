import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/widgets/history_dialogs.dart';
import '../models/group_state.dart';
import 'create_group_sheet.dart';
import 'group_member.dart';

Future<void> showGroupInfoDialog(BuildContext context, String groupId) => showDialog<void>(
  context: context,
  builder: (_) => GroupInfoDialog(groupId: groupId),
);

enum _MemberAction { promote, demote, remove }

class GroupInfoDialog extends ConsumerStatefulWidget {
  const GroupInfoDialog({super.key, required this.groupId});

  final String groupId;

  @override
  ConsumerState<GroupInfoDialog> createState() => _GroupInfoDialogState();
}

class _GroupInfoDialogState extends ConsumerState<GroupInfoDialog> {
  bool _busy = false;

  String get _userId => ref.read(authControllerProvider).session?.userId ?? '';

  void _notice(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  String get _failed => tx(
    en: 'The change could not be saved. Check your connection.',
    pt: 'Não foi possível salvar a alteração. Verifique sua conexão.',
    es: 'No se pudo guardar el cambio. Revisa tu conexión.',
  );

  Future<bool> _update(GroupState Function(GroupState current) change, {Iterable<String> notify = const []}) async {
    setState(() => _busy = true);
    try {
      final updated = await ref.read(chatControllerProvider.notifier).updateGroup(widget.groupId, change, notify: notify);
      if (updated == null && mounted) _notice(_failed);
      return updated != null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body, String action, {bool danger = true}) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.surfaceElevated,
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
            ),
            FilledButton(
              key: const ValueKey('group_confirm'),
              style: danger ? FilledButton.styleFrom(backgroundColor: AppColors.neonRed, foregroundColor: Colors.white) : null,
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _rename(GroupState group) async {
    final controller = TextEditingController(text: group.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        title: Text(tx(en: 'Group name', pt: 'Nome do grupo', es: 'Nombre del grupo')),
        content: TextField(
          key: const ValueKey('group_rename_field'),
          controller: controller,
          autofocus: true,
          maxLength: GroupState.maxNameLength,
          style: const TextStyle(color: Colors.white),
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('group_rename_save'),
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
          ),
        ],
      ),
    );
    controller.dispose();
    final clean = GroupState.cleanName(name ?? '');
    if (clean.isEmpty || clean == group.name) return;
    await _update((current) => current.next(name: clean));
  }

  Future<void> _changePhoto(GroupState group) async {
    final photo = await pickGroupPhoto();
    if (photo == null || !mounted) return;
    if (photo.isEmpty) {
      _notice(tx(en: 'This image could not be used.', pt: 'Não foi possível usar esta imagem.', es: 'No se pudo usar esta imagen.'));
      return;
    }
    await _update((current) => current.next(photo: photo));
  }

  Future<void> _addMembers(GroupState group) async {
    final picked = await showFriendPicker(
      context,
      title: tx(en: 'Add participants', pt: 'Adicionar participantes', es: 'Agregar participantes'),
      exclude: group.members.toSet(),
      limit: GroupState.maxMembers - group.members.length,
    );
    if (picked == null || picked.isEmpty) return;
    await _update((current) => current.next(members: {...current.members, ...picked}));
  }

  Future<void> _memberAction(GroupState group, String memberId, _MemberAction action, String name) async {
    switch (action) {
      case _MemberAction.promote:
        await _update((current) => current.next(admins: {...current.admins, memberId}));
      case _MemberAction.demote:
        await _update((current) => current.next(admins: current.admins.where((admin) => admin != memberId)));
      case _MemberAction.remove:
        final confirmed = await _confirm(
          tx(en: 'Remove $name?', pt: 'Remover $name?', es: '¿Quitar a $name?'),
          tx(
            en: '$name will no longer receive messages from this group.',
            pt: '$name não vai mais receber mensagens deste grupo.',
            es: '$name ya no recibirá mensajes de este grupo.',
          ),
          tx(en: 'Remove', pt: 'Remover', es: 'Quitar'),
        );
        if (!confirmed) return;
        await _update(
          (current) => current.next(members: current.members.where((member) => member != memberId), admins: current.admins.where((admin) => admin != memberId)),
          notify: [memberId],
        );
    }
  }

  Future<String?> _chooseHeir(GroupState group) => showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      backgroundColor: AppColors.surfaceElevated,
      title: Text(tx(en: 'Choose a new admin', pt: 'Escolha um novo administrador', es: 'Elige un nuevo administrador')),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            tx(
              en: 'You are the last admin. Someone needs to manage the group after you leave.',
              pt: 'Você é o último administrador. Alguém precisa cuidar do grupo depois que você sair.',
              es: 'Eres el último administrador. Alguien debe gestionar el grupo cuando salgas.',
            ),
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
        ),
        for (final member in group.members.where((member) => member != _userId))
          Consumer(
            builder: (context, ref, _) {
              final info = ref.watch(groupMemberProvider(member));
              return SimpleDialogOption(
                key: ValueKey('group_heir_$member'),
                onPressed: () => Navigator.pop(dialogContext, member),
                child: Row(
                  children: [
                    AppAvatar(photo: info.photo, name: info.name, radius: 16),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(info.name, style: const TextStyle(color: Colors.white)),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    ),
  );

  Future<void> _leave(GroupState group) async {
    final lastAdmin = group.isAdmin(_userId) && group.admins.length == 1 && group.members.length > 1;
    final confirmed = await _confirm(
      tx(en: 'Leave "${group.name}"?', pt: 'Sair de "${group.name}"?', es: '¿Salir de "${group.name}"?'),
      tx(
        en: 'You will stop receiving messages from this group. The history stays on this device until you delete it.',
        pt: 'Você deixará de receber mensagens deste grupo. O histórico fica neste aparelho até você apagá-lo.',
        es: 'Dejarás de recibir mensajes de este grupo. El historial se queda en este dispositivo hasta que lo borres.',
      ),
      tx(en: 'Leave', pt: 'Sair', es: 'Salir'),
    );
    if (!confirmed || !mounted) return;
    String? heir;
    if (lastAdmin) {
      heir = await _chooseHeir(group);
      if (heir == null) return;
    }
    setState(() => _busy = true);
    final left = await ref.read(chatControllerProvider.notifier).leaveGroup(widget.groupId, heir: heir);
    if (!mounted) return;
    setState(() => _busy = false);
    if (left) {
      Navigator.pop(context);
    } else {
      _notice(_failed);
    }
  }

  Future<void> _end(GroupState group) async {
    final confirmed = await _confirm(
      tx(en: 'End the group?', pt: 'Encerrar o grupo?', es: '¿Terminar el grupo?'),
      tx(
        en: 'Nobody will be able to send messages anymore. Each member keeps their own history.',
        pt: 'Ninguém poderá mais enviar mensagens. Cada membro mantém o próprio histórico.',
        es: 'Nadie podrá enviar más mensajes. Cada miembro conserva su propio historial.',
      ),
      tx(en: 'End group', pt: 'Encerrar grupo', es: 'Terminar grupo'),
    );
    if (confirmed) await _update((current) => current.next(ended: true));
  }

  Widget _memberTile(GroupState group, String memberId, bool admin) {
    final info = ref.watch(groupMemberProvider(memberId));
    final memberAdmin = group.isAdmin(memberId);
    final protectedCreator = memberId == group.creator && _userId != group.creator;
    final actions = admin && !info.self && !group.ended && !protectedCreator;
    return ListTile(
      key: ValueKey('group_member_$memberId'),
      contentPadding: EdgeInsets.zero,
      leading: AppAvatar(photo: info.photo, name: info.name, radius: 18),
      title: Text(
        info.name,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
      ),
      subtitle: info.friend || info.self
          ? null
          : Text(
              tx(en: 'Not in your friends', pt: 'Não está nos seus amigos', es: 'No está en tus amigos'),
              style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (memberAdmin)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: AppColors.neonCyan.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(4)),
              child: Text(
                tx(en: 'Admin', pt: 'Admin', es: 'Admin'),
                style: const TextStyle(color: AppColors.neonCyan, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          if (actions)
            PopupMenuButton<_MemberAction>(
              key: ValueKey('group_member_menu_$memberId'),
              enabled: !_busy,
              icon: const Icon(Icons.more_vert, color: AppColors.textMuted, size: 20),
              color: AppColors.surfaceElevated,
              onSelected: (action) => _memberAction(group, memberId, action, info.name),
              itemBuilder: (_) => [
                if (memberAdmin)
                  PopupMenuItem(
                    value: _MemberAction.demote,
                    child: Text(tx(en: 'Remove as admin', pt: 'Remover como administrador', es: 'Quitar como administrador')),
                  )
                else
                  PopupMenuItem(
                    value: _MemberAction.promote,
                    child: Text(tx(en: 'Make admin', pt: 'Tornar administrador', es: 'Hacer administrador')),
                  ),
                PopupMenuItem(
                  value: _MemberAction.remove,
                  child: Text(
                    tx(en: 'Remove from group', pt: 'Remover do grupo', es: 'Quitar del grupo'),
                    style: const TextStyle(color: AppColors.neonRed),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final group = ref.watch(chatControllerProvider.select((chat) => chat.groups[widget.groupId]));
    final inGroup = ref.watch(chatControllerProvider.select((chat) => chat.inGroup(widget.groupId)));
    final muted = ref.watch(chatControllerProvider.select((chat) => chat.mutes[widget.groupId]?.messages ?? false));
    if (group == null) return const SizedBox.shrink();
    final userId = _userId;
    final admin = inGroup && group.isAdmin(userId) && !group.ended;
    final members = [...group.members]..sort((a, b) => (group.isAdmin(b) ? 1 : 0).compareTo(group.isAdmin(a) ? 1 : 0));
    final status = group.ended
        ? tx(en: 'This group has ended', pt: 'Este grupo foi encerrado', es: 'Este grupo terminó')
        : !inGroup
        ? tx(en: 'You are no longer in this group', pt: 'Você não faz mais parte deste grupo', es: 'Ya no formas parte de este grupo')
        : tx(en: '${group.members.length} participants', pt: '${group.members.length} participantes', es: '${group.members.length} participantes');
    return Dialog(
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_busy) const LinearProgressIndicator(minHeight: 2, color: AppColors.neonCyan, backgroundColor: Colors.transparent),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                children: [
                  Center(
                    child: InkWell(
                      key: const ValueKey('group_info_photo'),
                      customBorder: const CircleBorder(),
                      onTap: admin && !_busy ? () => _changePhoto(group) : null,
                      child: AppAvatar(photo: group.photoBytes, name: group.name, radius: 40),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          group.name,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (admin)
                        IconButton(
                          key: const ValueKey('group_rename'),
                          tooltip: tx(en: 'Rename', pt: 'Renomear', es: 'Renombrar'),
                          icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.textMuted),
                          onPressed: _busy ? null : () => _rename(group),
                        ),
                    ],
                  ),
                  Text(
                    status,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  if (inGroup)
                    SwitchListTile(
                      key: const ValueKey('group_mute'),
                      contentPadding: EdgeInsets.zero,
                      value: muted,
                      title: Text(tx(en: 'Mute notifications', pt: 'Silenciar notificações', es: 'Silenciar notificaciones')),
                      onChanged: (value) {
                        final controller = ref.read(chatControllerProvider.notifier);
                        if (value) {
                          controller.mute(widget.groupId, messages: true, calls: true);
                        } else {
                          controller.unmute(widget.groupId);
                        }
                      },
                    ),
                  if (admin)
                    SwitchListTile(
                      key: const ValueKey('group_only_admins'),
                      contentPadding: EdgeInsets.zero,
                      value: group.onlyAdminsSend,
                      title: Text(tx(en: 'Only admins can send', pt: 'Só administradores enviam', es: 'Solo los administradores envían')),
                      onChanged: _busy ? null : (value) => _update((current) => current.next(onlyAdminsSend: value)),
                    ),
                  const Divider(color: AppColors.border),
                  if (admin && group.members.length < GroupState.maxMembers)
                    ListTile(
                      key: const ValueKey('group_add_members'),
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        radius: 18,
                        backgroundColor: AppColors.bubbleFriend,
                        child: Icon(Icons.person_add_alt_1, size: 18, color: AppColors.neonCyan),
                      ),
                      title: Text(
                        tx(en: 'Add participants', pt: 'Adicionar participantes', es: 'Agregar participantes'),
                        style: const TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.w600),
                      ),
                      onTap: _busy ? null : () => _addMembers(group),
                    ),
                  for (final member in members) _memberTile(group, member, admin),
                  const Divider(color: AppColors.border),
                  if (inGroup)
                    ListTile(
                      key: const ValueKey('group_leave'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.logout, color: AppColors.neonRed),
                      title: Text(
                        tx(en: 'Leave group', pt: 'Sair do grupo', es: 'Salir del grupo'),
                        style: const TextStyle(color: AppColors.neonRed),
                      ),
                      onTap: _busy ? null : () => _leave(group),
                    ),
                  if (admin)
                    ListTile(
                      key: const ValueKey('group_end'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.block, color: AppColors.neonRed),
                      title: Text(
                        tx(en: 'End group for everyone', pt: 'Encerrar grupo para todos', es: 'Terminar grupo para todos'),
                        style: const TextStyle(color: AppColors.neonRed),
                      ),
                      onTap: _busy ? null : () => _end(group),
                    ),
                  if (inGroup)
                    ListTile(
                      key: const ValueKey('group_export'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.download_outlined, color: AppColors.neonCyan),
                      title: Text(
                        tx(en: 'Export chat', pt: 'Exportar conversa', es: 'Exportar conversación'),
                        style: const TextStyle(color: AppColors.neonCyan),
                      ),
                      onTap: _busy ? null : () => showExportGroup(context, ref, widget.groupId, group.name),
                    ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tx(en: 'Close', pt: 'Fechar', es: 'Cerrar')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
