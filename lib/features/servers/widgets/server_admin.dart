import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/api_client.dart';
import '../../chat/models/contact_settings.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/providers/friends_providers.dart';
import 'server_profile_editor.dart';
import '../models/server.dart';
import '../protocol/certificate.dart';
import '../protocol/server_state.dart';
import '../providers/servers_providers.dart';
import '../services/server_node.dart';
import '../services/server_photo.dart';
import '../services/servers_api.dart';
import '../services/servers_hub.dart';
import 'server_panels.dart';
import '../../security/widgets/safety_number_dialog.dart';

String roleName(ServerRole role) => switch (role) {
  ServerRole.owner => tx(en: 'Owner', pt: 'Dono', es: 'Dueño'),
  ServerRole.admin => tx(en: 'Admin', pt: 'Administrador', es: 'Administrador'),
  ServerRole.moderator => tx(en: 'Moderator', pt: 'Moderador', es: 'Moderador'),
  ServerRole.member => tx(en: 'Member', pt: 'Membro', es: 'Miembro'),
};

String accessName(ServerRole role) => switch (role) {
  ServerRole.member => tx(en: 'Everyone', pt: 'Todos', es: 'Todos'),
  ServerRole.moderator => tx(en: 'Moderators and above', pt: 'Moderadores para cima', es: 'Moderadores en adelante'),
  _ => tx(en: 'Admins only', pt: 'Só administradores', es: 'Solo administradores'),
};

String slowName(int seconds) => switch (seconds) {
  0 => tx(en: 'Off', pt: 'Desligado', es: 'Apagado'),
  < 60 => '${seconds}s',
  < 3600 => '${seconds ~/ 60} min',
  _ => '${seconds ~/ 3600} h',
};

const slowOptions = [0, 5, 10, 30, 60, 300, 900, 3600];

String adminError(Object error) => switch (error is String ? error : serversError(error)) {
  'ERR_FORBIDDEN' ||
  'ERR_ACCESS_DENIED' => tx(en: 'You do not have permission for that.', pt: 'Você não tem permissão para isso.', es: 'No tienes permiso para eso.'),
  _ => tx(
    en: 'Could not do that now. Check your connection and try again.',
    pt: 'Não foi possível agora. Verifique a conexão e tente de novo.',
    es: 'No se pudo ahora. Revisa la conexión e inténtalo de nuevo.',
  ),
};

Future<bool> runAdmin(BuildContext context, Future<void> Function() action) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    return true;
  } on Exception catch (error) {
    messenger.showSnackBar(SnackBar(content: Text(adminError(error)), backgroundColor: AppColors.neonRed));
    return false;
  }
}

Color memberColor(ServerNode node, String userId) {
  final custom = node.customRoleOf(userId);
  return custom != null ? Color(custom.color) : roleColor(node.roleOf(userId));
}

Color roleColor(ServerRole role) => switch (role) {
  ServerRole.owner => const Color(0xFFF0B232),
  ServerRole.admin => const Color(0xFFFF6B6B),
  ServerRole.moderator => const Color(0xFF4FD17E),
  ServerRole.member => const Color(0xFFE6E8EB),
};

Future<void> showMemberProfile(BuildContext context, String serverId, String userId) => showDialog<void>(
  context: context,
  builder: (_) => _MemberProfile(serverId: serverId, userId: userId),
);

class _MemberProfile extends ConsumerWidget {
  const _MemberProfile({required this.serverId, required this.userId});

  final String serverId;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final node = ref.watch(serverNodeProvider(serverId));
    final hub = ref.watch(serversHubProvider);
    if (node == null || hub == null) return const SizedBox.shrink();
    final member = node.memberOf(userId);
    if (member == null) return const SizedBox.shrink();
    final look = memberLook(node, userId, ref.watch(memberAliasesProvider));
    final role = node.roleOf(userId);
    final mutedUntil = node.mutedUntil(userId);
    final mine = node.roleOf(node.myId);
    final canRole = node.can(Permission.manageRoles) && node.outranks(userId);
    final canMute = node.can(Permission.mute) && node.outranks(userId);
    final canBan = node.can(Permission.kick) && node.outranks(userId);
    final grantable = [ServerRole.member, ServerRole.moderator, if (mine == ServerRole.owner) ServerRole.admin];
    Future<void> mute(Duration? duration) async {
      Navigator.pop(context);
      await runAdmin(context, () async {
        if (!await node.mute(userId, duration)) throw const ServersException('ERR_FORBIDDEN');
      });
    }

    final mineProfile = userId == node.myId;
    final friend = !mineProfile && ref.watch(friendsProvider.select((state) => state.accepted.any((item) => item.id == userId)));
    final color = memberColor(node, userId);
    final custom = node.customRoleOf(userId);
    return Dialog(
      key: const ValueKey('member_profile'),
      backgroundColor: AppColors.dialogBackground,
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(height: 64, color: AppColors.forId(userId).withValues(alpha: 0.85)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Transform.translate(
                      offset: const Offset(0, -28),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(color: AppColors.dialogBackground, shape: BoxShape.circle),
                        child: MemberAvatar(userId: userId, name: look.name, size: 64, photo: look.photo),
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(0, -20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            mineProfile ? '${look.name} ${tx(en: '(you)', pt: '(você)', es: '(tú)')}' : look.name,
                            key: const ValueKey('member_profile_name'),
                            style: TextStyle(
                              color: color,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              fontStyle: look.aliased ? FontStyle.italic : FontStyle.normal,
                            ),
                          ),
                          if (look.aliased)
                            Text(
                              tx(
                                en: 'In this server: ${member.displayName}',
                                pt: 'Neste servidor: ${member.displayName}',
                                es: 'En este servidor: ${member.displayName}',
                              ),
                              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                            ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              _Tag(roleName(role), roleColor(role)),
                              if (custom != null) _Tag(custom.name, Color(custom.color)),
                              if (!mineProfile)
                                member.online
                                    ? _Tag(tx(en: 'Connected to you', pt: 'Conectado a você', es: 'Conectado contigo'), const Color(0xFF4FD17E))
                                    : _Tag(tx(en: 'No direct connection', pt: 'Sem conexão direta', es: 'Sin conexión directa'), AppColors.textSecondary),
                              if (friend) _Tag(tx(en: 'Friend', pt: 'Amigo', es: 'Amigo'), AppColors.neonCyan),
                              if (mutedUntil != null)
                                _Tag(
                                  tx(
                                    en: 'Muted until ${clockOf(mutedUntil * 1000)}',
                                    pt: 'Silenciado até ${clockOf(mutedUntil * 1000)}',
                                    es: 'Silenciado hasta ${clockOf(mutedUntil * 1000)}',
                                  ),
                                  const Color(0xFFF0B232),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    _HandleSection(serverId: serverId, userId: userId, mine: mineProfile, friend: friend),
                    const SizedBox(height: 12),
                    if (mineProfile)
                      _ProfileButton(
                        key: const ValueKey('member_profile_edit'),
                        icon: Icons.edit_outlined,
                        label: tx(en: 'Edit server profile', pt: 'Editar perfil no servidor', es: 'Editar perfil en el servidor'),
                        onPressed: () => showServerProfileEditor(context, node),
                      )
                    else
                      _ProfileButton(
                        key: const ValueKey('member_profile_alias'),
                        icon: Icons.label_outline,
                        label: look.aliased
                            ? tx(en: 'Change nickname', pt: 'Mudar apelido', es: 'Cambiar apodo')
                            : tx(en: 'Add nickname', pt: 'Adicionar apelido', es: 'Añadir apodo'),
                        onPressed: () => _editAlias(context, ref, look.aliased ? look.name : ''),
                      ),
                    if (canRole) ...[
                      const SizedBox(height: 20),
                      Text(
                        tx(en: 'Role', pt: 'Cargo', es: 'Cargo'),
                        style: const TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final option in grantable)
                            ChoiceChip(
                              key: ValueKey('member_role_${option.name}'),
                              label: Text(roleName(option)),
                              selected: role == option,
                              selectedColor: AppColors.neonCyan.withValues(alpha: 0.25),
                              onSelected: role == option ? null : (_) => _grant(context, node, hub, option),
                            ),
                        ],
                      ),
                      if (role != ServerRole.member)
                        TextButton.icon(
                          key: const ValueKey('member_permissions'),
                          onPressed: () => _grant(context, node, hub, role),
                          icon: const Icon(Icons.tune, size: 18),
                          label: Text(tx(en: 'Permissions', pt: 'Permissões', es: 'Permisos')),
                        ),
                    ],
                    if (canRole && node.customRoles.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        tx(en: 'Custom role', pt: 'Cargo personalizado', es: 'Cargo personalizado'),
                        style: const TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            key: const ValueKey('member_custom_role_none'),
                            label: Text(tx(en: 'None', pt: 'Nenhum', es: 'Ninguno')),
                            selected: custom == null,
                            onSelected: custom == null
                                ? null
                                : (_) => runAdmin(context, () async {
                                    if (!await node.assignCustomRole(userId, null)) throw const ServersException('ERR_FORBIDDEN');
                                  }),
                          ),
                          for (final option in node.customRoles)
                            ChoiceChip(
                              key: ValueKey('member_custom_role_${option.id}'),
                              avatar: CircleAvatar(radius: 6, backgroundColor: Color(option.color)),
                              label: Text(option.name),
                              selected: custom?.id == option.id,
                              selectedColor: Color(option.color).withValues(alpha: 0.25),
                              onSelected: custom?.id == option.id
                                  ? null
                                  : (_) => runAdmin(context, () async {
                                      if (!await node.assignCustomRole(userId, option.id)) throw const ServersException('ERR_FORBIDDEN');
                                    }),
                            ),
                        ],
                      ),
                    ],
                    if (canMute) ...[
                      const SizedBox(height: 20),
                      Text(
                        tx(en: 'Mute', pt: 'Silenciar', es: 'Silenciar'),
                        style: const TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (label, duration) in [
                            ('10 min', const Duration(minutes: 10)),
                            ('1 h', const Duration(hours: 1)),
                            ('1 ${tx(en: 'day', pt: 'dia', es: 'día')}', const Duration(days: 1)),
                            ('7 ${tx(en: 'days', pt: 'dias', es: 'días')}', const Duration(days: 7)),
                          ])
                            ActionChip(key: ValueKey('member_mute_${duration.inMinutes}'), label: Text(label), onPressed: () => mute(duration)),
                          if (mutedUntil != null)
                            ActionChip(
                              key: const ValueKey('member_unmute'),
                              avatar: const Icon(Icons.volume_up_rounded, size: 16),
                              label: Text(tx(en: 'Remove mute', pt: 'Tirar silêncio', es: 'Quitar silencio')),
                              onPressed: () => mute(null),
                            ),
                        ],
                      ),
                    ],
                    if (userId != node.myId) ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          key: const ValueKey('member_safety_number'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.neonCyan,
                            side: BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.5)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.verified_user_outlined, size: 18),
                          label: Text(tx(en: 'Safety number', pt: 'Código de segurança', es: 'Número de seguridad')),
                          onPressed: () => SafetyNumberDialog.showForPeer(context, ref, peerId: userId, peerName: member.displayName),
                        ),
                      ),
                    ],
                    if (canBan) ...[
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          key: const ValueKey('member_ban'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.neonRed,
                            side: const BorderSide(color: AppColors.neonRed),
                          ),
                          icon: const Icon(Icons.block),
                          label: Text(tx(en: 'Remove and ban', pt: 'Expulsar e banir', es: 'Expulsar y banear')),
                          onPressed: () async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (dialogContext) => AlertDialog(
                                backgroundColor: AppColors.dialogBackground,
                                title: Text(tx(en: 'Ban ${member.displayName}?', pt: 'Banir ${member.displayName}?', es: '¿Banear a ${member.displayName}?')),
                                content: Text(
                                  tx(
                                    en: 'They leave the server, cannot come back with invites and lose access to private channels.',
                                    pt: 'A pessoa sai do servidor, não volta com convites e perde o acesso aos canais privados.',
                                    es: 'La persona sale del servidor, no puede volver con invitaciones y pierde el acceso a los canales privados.',
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(dialogContext, false),
                                    child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
                                  ),
                                  FilledButton(
                                    key: const ValueKey('member_ban_confirm'),
                                    style: FilledButton.styleFrom(backgroundColor: AppColors.neonRed),
                                    onPressed: () => Navigator.pop(dialogContext, true),
                                    child: Text(tx(en: 'Ban', pt: 'Banir', es: 'Banear')),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed != true || !context.mounted) return;
                            Navigator.pop(context);
                            await runAdmin(context, () => hub.ban(serverId, userId));
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _grant(BuildContext context, ServerNode node, ServersHub hub, ServerRole role) async {
    if (role == ServerRole.member) {
      await runAdmin(context, () => hub.setRole(serverId, userId, role));
      return;
    }
    final current = node.roleOf(userId) == role ? node.permissionsOf(userId) : (role == ServerRole.admin ? Permission.admin : Permission.moderator);
    final permissions = await showPermissionsDialog(context, role: role, initial: current & node.grantablePermissions, allowed: node.grantablePermissions);
    if (permissions == null || !context.mounted) return;
    await runAdmin(context, () => hub.setRole(serverId, userId, role, permissions: permissions));
  }

  Future<void> _editAlias(BuildContext context, WidgetRef ref, String current) async {
    final controller = TextEditingController(text: current);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.dialogBackground,
        title: Text(tx(en: 'Nickname', pt: 'Apelido', es: 'Apodo')),
        content: TextField(
          key: const ValueKey('member_alias_field'),
          controller: controller,
          autofocus: true,
          maxLength: Nickname.maxLength,
          decoration: InputDecoration(
            helperText: tx(en: 'Only you see it.', pt: 'Só você vê.', es: 'Solo tú lo ves.'),
          ),
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
        ),
        actions: [
          if (current.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, ''),
              child: Text(
                tx(en: 'Remove', pt: 'Remover', es: 'Quitar'),
                style: const TextStyle(color: AppColors.neonRed),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('member_alias_save'),
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result != null) ref.read(chatControllerProvider.notifier).setNickname(userId, result);
  }
}

String permissionName(int permission) => switch (permission) {
  Permission.createInvite => tx(en: 'Create invites', pt: 'Criar convites', es: 'Crear invitaciones'),
  Permission.revokeInvite => tx(en: 'Cancel invites', pt: 'Cancelar convites', es: 'Cancelar invitaciones'),
  Permission.kick => tx(en: 'Ban members', pt: 'Banir membros', es: 'Banear miembros'),
  Permission.mute => tx(en: 'Mute members', pt: 'Silenciar membros', es: 'Silenciar miembros'),
  Permission.manageChannels => tx(en: 'Manage channels', pt: 'Gerenciar canais', es: 'Gestionar canales'),
  Permission.manageRoles => tx(en: 'Manage roles', pt: 'Gerenciar cargos', es: 'Gestionar cargos'),
  Permission.deleteMessages => tx(en: 'Delete messages', pt: 'Apagar mensagens', es: 'Eliminar mensajes'),
  Permission.moveVoice => tx(en: 'Move and disconnect in voice', pt: 'Mover e desconectar na voz', es: 'Mover y desconectar en la voz'),
  _ => '',
};

Future<int?> showPermissionsDialog(BuildContext context, {required ServerRole role, required int initial, required int allowed}) {
  var chosen = initial;
  return showDialog<int>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialog) => AlertDialog(
        key: const ValueKey('permissions_dialog'),
        backgroundColor: AppColors.dialogBackground,
        title: Text(tx(en: '${roleName(role)} permissions', pt: 'Permissões de ${roleName(role)}', es: 'Permisos de ${roleName(role)}')),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tx(
                    en: 'You can only give what you have yourself.',
                    pt: 'Você só pode dar o que você mesmo tem.',
                    es: 'Solo puedes dar lo que tú mismo tienes.',
                  ),
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
                for (var bit = 0; bit < 8; bit++)
                  CheckboxListTile(
                    key: ValueKey('permission_${1 << bit}'),
                    contentPadding: EdgeInsets.zero,
                    value: chosen & (1 << bit) != 0,
                    onChanged: allowed & (1 << bit) == 0
                        ? null
                        : (value) => setDialog(() => chosen = value == true ? chosen | (1 << bit) : chosen & ~(1 << bit)),
                    title: Text(permissionName(1 << bit)),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('permissions_save'),
            onPressed: chosen == 0 ? null : () => Navigator.pop(dialogContext, chosen),
            child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
          ),
        ],
      ),
    ),
  );
}

class _ProfileButton extends StatelessWidget {
  const _ProfileButton({super.key, required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.neonCyan,
        side: BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.5)),
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: Icon(icon, size: 18),
      label: Text(label),
      onPressed: onPressed,
    ),
  );
}

class _HandleSection extends ConsumerStatefulWidget {
  const _HandleSection({required this.serverId, required this.userId, required this.mine, required this.friend});

  final String serverId;
  final String userId;
  final bool mine;
  final bool friend;

  @override
  ConsumerState<_HandleSection> createState() => _HandleSectionState();
}

class _HandleSectionState extends ConsumerState<_HandleSection> {
  bool _busy = false;
  String? _notice;

  (String, String) get _key => (widget.serverId, widget.userId);

  Future<void> _share(bool show) async {
    final hub = ref.read(serversHubProvider);
    if (hub == null) return;
    setState(() => _busy = true);
    try {
      await hub.api.shareHandle(widget.serverId, show);
      ref.invalidate(memberHandleProvider(_key));
      _notice = null;
    } on ApiException {
      _notice = tx(en: 'Could not change this now.', pt: 'Não foi possível mudar agora.', es: 'No se pudo cambiar ahora.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _addFriend(String handle) async {
    setState(() => _busy = true);
    final result = await ref.read(friendsProvider.notifier).request(handle);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _notice = result.error == null
          ? tx(en: 'Friend request sent.', pt: 'Pedido de amizade enviado.', es: 'Solicitud de amistad enviada.')
          : tx(en: 'Could not send the request.', pt: 'Não foi possível enviar o pedido.', es: 'No se pudo enviar la solicitud.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(memberHandleProvider(_key));
    final handle = info.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tx(en: 'IDENTIFIER', pt: 'IDENTIFICADOR', es: 'IDENTIFICADOR'),
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.4),
        ),
        const SizedBox(height: 6),
        if (info.isLoading && !info.hasValue)
          const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
        else if (handle == null)
          Text(
            info.hasError
                ? tx(en: 'Could not load now.', pt: 'Não foi possível carregar agora.', es: 'No se pudo cargar ahora.')
                : tx(en: 'Not shared in this server.', pt: 'Não compartilhado neste servidor.', es: 'No compartido en este servidor.'),
            key: const ValueKey('member_handle_hidden'),
            style: const TextStyle(color: AppColors.textMuted),
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  handle.handle,
                  key: const ValueKey('member_handle'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: tx(en: 'Copy', pt: 'Copiar', es: 'Copiar'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy_rounded, size: 18, color: AppColors.textMuted),
                onPressed: () => Clipboard.setData(ClipboardData(text: handle.handle)),
              ),
            ],
          ),
          if (!widget.mine && !handle.shared)
            Text(
              tx(
                en: 'Hidden from members. You see it as owner or admin.',
                pt: 'Oculto para os membros. Você vê por ser dono ou administrador.',
                es: 'Oculto para los miembros. Lo ves por ser dueño o administrador.',
              ),
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          if (widget.mine)
            SwitchListTile(
              key: const ValueKey('member_handle_share'),
              contentPadding: EdgeInsets.zero,
              value: handle.shared,
              onChanged: _busy ? null : _share,
              title: Text(tx(en: 'Show to members', pt: 'Mostrar aos membros', es: 'Mostrar a los miembros')),
              subtitle: Text(
                tx(
                  en: 'Lets people add you as a friend. The owner and admins always see it.',
                  pt: 'Permite que te adicionem como amigo. O dono e os administradores sempre veem.',
                  es: 'Permite que te agreguen como amigo. El dueño y los administradores siempre lo ven.',
                ),
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            )
          else if (!widget.friend)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.icon(
                key: const ValueKey('member_add_friend'),
                onPressed: _busy ? null : () => _addFriend(handle.handle),
                icon: const Icon(Icons.person_add_alt_1, size: 18),
                label: Text(tx(en: 'Add friend', pt: 'Adicionar amigo', es: 'Añadir amigo')),
              ),
            ),
        ],
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_notice!, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          ),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(6)),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
    ),
  );
}

Future<void> showChannelDialog(BuildContext context, ServerNode node, {ServerChannel? channel, ChannelKind? kind, String category = ''}) => showDialog<void>(
  context: context,
  builder: (_) => _ChannelDialog(node: node, channel: channel, kind: kind ?? ChannelKind.text, category: category),
);

class _ChannelDialog extends StatefulWidget {
  const _ChannelDialog({required this.node, this.channel, this.kind = ChannelKind.text, this.category = ''});

  final ServerNode node;
  final ServerChannel? channel;
  final ChannelKind kind;
  final String category;

  @override
  State<_ChannelDialog> createState() => _ChannelDialogState();
}

class _ChannelDialogState extends State<_ChannelDialog> {
  late final _name = TextEditingController(text: widget.channel?.name ?? '');
  late final _category = TextEditingController(text: widget.channel?.category ?? widget.category);
  late ServerRole _access = widget.channel?.minRole ?? ServerRole.member;
  late final Set<String> _roles = {...?widget.channel?.roles};
  late int _slow = widget.channel?.slowMode ?? 0;
  late ChannelKind _kind = widget.kind;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final node = widget.node;
    final channel = widget.channel;
    final ok = channel == null
        ? await node.createChannel(_name.text, kind: _kind, category: _category.text, minRole: _access, roles: _roles.toList())
        : await node.updateChannel(channel.id, name: _name.text, category: _category.text, slowMode: _slow, minRole: _access, roles: _roles.toList());
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(adminError('ERR_FORBIDDEN'))));
    }
  }

  Future<void> _delete() async {
    final channel = widget.channel!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.dialogBackground,
        title: Text(tx(en: 'Delete #${channel.name}?', pt: 'Apagar #${channel.name}?', es: '¿Eliminar #${channel.name}?')),
        content: Text(tx(en: 'Its messages disappear for everyone.', pt: 'As mensagens somem para todos.', es: 'Sus mensajes desaparecen para todos.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('channel_delete_confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.neonRed),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tx(en: 'Delete', pt: 'Apagar', es: 'Eliminar')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await widget.node.removeChannel(channel.id);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tx(
              en: 'A server needs at least one text channel.',
              pt: 'O servidor precisa de pelo menos um canal de texto.',
              es: 'El servidor necesita al menos un canal de texto.',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.channel != null;
    final mine = widget.node.roleOf(widget.node.myId);
    final accessOptions = [ServerRole.member, ServerRole.moderator, ServerRole.admin].where((role) => role.index <= mine.index || mine == ServerRole.owner);
    return AlertDialog(
      backgroundColor: AppColors.dialogBackground,
      title: Text(
        editing ? tx(en: 'Channel settings', pt: 'Configurar canal', es: 'Configurar canal') : tx(en: 'New channel', pt: 'Novo canal', es: 'Nuevo canal'),
      ),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!editing)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SegmentedButton<ChannelKind>(
                    key: const ValueKey('channel_kind'),
                    segments: [
                      ButtonSegment(
                        value: ChannelKind.text,
                        icon: const Icon(Icons.tag),
                        label: Text(tx(en: 'Text', pt: 'Texto', es: 'Texto')),
                      ),
                      ButtonSegment(
                        value: ChannelKind.voice,
                        icon: const Icon(Icons.volume_up_rounded),
                        label: Text(tx(en: 'Voice', pt: 'Voz', es: 'Voz')),
                      ),
                      ButtonSegment(
                        value: ChannelKind.media,
                        icon: const Icon(Icons.video_library_outlined),
                        label: Text(tx(en: 'Media', pt: 'Mídia', es: 'Medios')),
                      ),
                    ],
                    selected: {_kind},
                    onSelectionChanged: (value) => setState(() => _kind = value.first),
                  ),
                ),
              TextField(
                key: const ValueKey('server_channel_name'),
                controller: _name,
                autofocus: !editing,
                maxLength: ServerChannel.maxName,
                decoration: InputDecoration(
                  prefixText: (widget.channel?.kind ?? _kind) == ChannelKind.text ? '# ' : null,
                  labelText: tx(en: 'Name', pt: 'Nome', es: 'Nombre'),
                ),
              ),
              TextField(
                key: const ValueKey('server_channel_category'),
                controller: _category,
                maxLength: ServerChannel.maxName,
                decoration: InputDecoration(
                  labelText: tx(en: 'Category (optional)', pt: 'Categoria (opcional)', es: 'Categoría (opcional)'),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tx(en: 'Who can see it', pt: 'Quem pode ver', es: 'Quién puede verlo'),
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final role in accessOptions)
                    ChoiceChip(
                      key: ValueKey('channel_access_${role.name}'),
                      label: Text(accessName(role)),
                      selected: _access == role,
                      selectedColor: AppColors.neonCyan.withValues(alpha: 0.25),
                      onSelected: (_) => setState(() => _access = role),
                    ),
                ],
              ),
              if (_access != ServerRole.member && widget.node.customRoles.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  tx(en: 'Also open to these custom roles', pt: 'Liberar também para estes cargos', es: 'Abrir también a estos cargos'),
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final role in widget.node.customRoles)
                      FilterChip(
                        key: ValueKey('channel_custom_role_${role.id}'),
                        avatar: CircleAvatar(radius: 6, backgroundColor: Color(role.color)),
                        label: Text(role.name),
                        selected: _roles.contains(role.id),
                        onSelected: (value) => setState(() => value ? _roles.add(role.id) : _roles.remove(role.id)),
                      ),
                  ],
                ),
              ],
              if (_access != ServerRole.member)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tx(
                      en: 'Private channels have their own key: whoever is not allowed cannot read them, not even through other devices.',
                      pt: 'Canais privados têm chave própria: quem não tem permissão não consegue ler, nem por outros aparelhos.',
                      es: 'Los canales privados tienen su propia clave: quien no tiene permiso no puede leerlos, ni desde otros dispositivos.',
                    ),
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                  ),
                ),
              if (editing) ...[
                if (widget.channel!.kind == ChannelKind.text) ...[
                  const SizedBox(height: 12),
                  Text(
                    tx(en: 'Slow mode', pt: 'Modo lento', es: 'Modo lento'),
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                  DropdownButton<int>(
                    key: const ValueKey('channel_slow_mode'),
                    value: slowOptions.contains(_slow) ? _slow : 0,
                    dropdownColor: AppColors.surfaceElevated,
                    items: [for (final option in slowOptions) DropdownMenuItem(value: option, child: Text(slowName(option)))],
                    onChanged: (value) => setState(() => _slow = value ?? 0),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    IconButton(
                      tooltip: tx(en: 'Move up', pt: 'Subir', es: 'Subir'),
                      icon: const Icon(Icons.arrow_upward_rounded),
                      onPressed: () => widget.node.moveChannel(widget.channel!.id, -1),
                    ),
                    IconButton(
                      tooltip: tx(en: 'Move down', pt: 'Descer', es: 'Bajar'),
                      icon: const Icon(Icons.arrow_downward_rounded),
                      onPressed: () => widget.node.moveChannel(widget.channel!.id, 1),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      key: const ValueKey('channel_delete'),
                      onPressed: _busy ? null : _delete,
                      icon: const Icon(Icons.delete_outline, color: AppColors.neonRed),
                      label: Text(
                        tx(en: 'Delete', pt: 'Apagar', es: 'Eliminar'),
                        style: const TextStyle(color: AppColors.neonRed),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        FilledButton(
          key: const ValueKey('server_channel_save'),
          onPressed: _busy ? null : _save,
          child: Text(editing ? tx(en: 'Save', pt: 'Salvar', es: 'Guardar') : tx(en: 'Create', pt: 'Criar', es: 'Crear')),
        ),
      ],
    );
  }
}

Future<void> showServerSettings(BuildContext context, Server server) => showDialog<void>(
  context: context,
  builder: (_) => ServerSettingsDialog(server: server),
);

class ServerSettingsDialog extends ConsumerStatefulWidget {
  const ServerSettingsDialog({super.key, required this.server});

  final Server server;

  @override
  ConsumerState<ServerSettingsDialog> createState() => _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends ConsumerState<ServerSettingsDialog> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 5, vsync: this)..addListener(_tabChanged);
  late final _name = TextEditingController(text: widget.server.name);
  late final _description = TextEditingController(text: widget.server.description);
  String? _icon;
  String? _banner;
  List<ServerInviteInfo>? _invites;
  String? _invitesError;
  int _maxUses = 0;
  int _validDays = 7;
  String? _created;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _icon = widget.server.icon;
    _banner = widget.server.banner;
  }

  @override
  void dispose() {
    _tabs.dispose();
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _tabChanged() {
    if (_tabs.index == 1 && _invites == null) unawaited(_loadInvites());
    setState(() {});
  }

  Future<void> _loadInvites() async {
    final hub = ref.read(serversHubProvider);
    if (hub == null) return;
    try {
      final list = await hub.invites(widget.server.id);
      if (mounted) setState(() => _invites = list.where((invite) => !invite.revoked).toList());
    } on Exception catch (error) {
      if (mounted) setState(() => _invitesError = adminError(error));
    }
  }

  Future<void> _pickIcon() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1024, maxHeight: 1024);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final encoded = await compute(encodeServerPhoto, bytes);
    if (encoded != null && mounted) setState(() => _icon = encoded);
  }

  Future<void> _pickBanner() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1920, maxHeight: 1080);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final encoded = await compute(encodeServerBanner, bytes);
    if (encoded != null && mounted) setState(() => _banner = encoded);
  }

  Future<void> _deleteServer() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmDeleteServerDialog(serverName: widget.server.name),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final error = await ref.read(serversControllerProvider.notifier).delete(widget.server.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(adminError(error))));
    }
  }

  Future<void> _saveOverview(ServerNode node) async {
    setState(() => _busy = true);
    final error = await ref.read(serversControllerProvider.notifier).update(widget.server.id, name: _name.text, description: _description.text);
    final iconChanged = (_icon ?? '') != (node.state?.icon ?? '');
    final bannerChanged = (_banner ?? '') != (node.state?.banner ?? '');
    if (iconChanged || bannerChanged) {
      await node.changeState((current) => current.next(icon: _icon ?? '', banner: _banner ?? ''));
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error == null ? tx(en: 'Saved.', pt: 'Salvo.', es: 'Guardado.') : adminError(error)),
      ),
    );
  }

  Future<void> _createInvite() async {
    setState(() => _busy = true);
    final (link, error) = await ref
        .read(serversControllerProvider.notifier)
        .invite(
          widget.server.id,
          maxUses: _maxUses,
          validFor: _validDays == 0 ? null : Duration(days: _validDays),
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _created = link;
      _invites = null;
    });
    if (link == null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(adminError(error ?? 'ERR_NETWORK'))));
    unawaited(_loadInvites());
  }

  Widget _overview(ServerNode node) {
    final owner = node.isOwner;
    final currentIcon = _icon ?? node.state?.icon ?? widget.server.icon;
    final currentBanner = _banner ?? node.state?.banner ?? widget.server.banner;
    final iconBytes = photoFrom(currentIcon);
    final bannerBytes = photoFrom(currentBanner);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (owner) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: AppColors.forId(widget.server.id),
                      borderRadius: BorderRadius.circular(16),
                      image: iconBytes != null ? DecorationImage(image: MemoryImage(iconBytes), fit: BoxFit.cover) : null,
                    ),
                    alignment: Alignment.center,
                    child: iconBytes == null ? const Icon(Icons.dns_rounded, color: Colors.white, size: 30) : null,
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    key: const ValueKey('server_settings_icon'),
                    onPressed: _busy ? null : _pickIcon,
                    child: Text(
                      tx(en: 'Icon', pt: 'Ícone', es: 'Icono'),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  if (currentIcon.isNotEmpty)
                    TextButton(
                      onPressed: _busy ? null : () => setState(() => _icon = ''),
                      child: Text(
                        tx(en: 'Remove', pt: 'Remover', es: 'Quitar'),
                        style: const TextStyle(color: AppColors.neonRed, fontSize: 11),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 64,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                        image: bannerBytes != null ? DecorationImage(image: MemoryImage(bannerBytes), fit: BoxFit.cover) : null,
                      ),
                      alignment: Alignment.center,
                      child: bannerBytes == null
                          ? Text(
                              tx(en: 'No banner', pt: 'Sem banner', es: 'Sin banner'),
                              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                            )
                          : null,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        TextButton(
                          key: const ValueKey('server_settings_banner'),
                          onPressed: _busy ? null : _pickBanner,
                          child: Text(
                            tx(en: 'Banner', pt: 'Banner', es: 'Banner'),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        if (currentBanner.isNotEmpty)
                          TextButton(
                            onPressed: _busy ? null : () => setState(() => _banner = ''),
                            child: Text(
                              tx(en: 'Remove', pt: 'Remover', es: 'Quitar'),
                              style: const TextStyle(color: AppColors.neonRed, fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        TextField(
          key: const ValueKey('server_settings_name'),
          controller: _name,
          enabled: owner,
          maxLength: 64,
          decoration: InputDecoration(
            labelText: tx(en: 'Server name', pt: 'Nome do servidor', es: 'Nombre del servidor'),
          ),
        ),
        TextField(
          controller: _description,
          enabled: owner,
          maxLength: 512,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: tx(en: 'Description', pt: 'Descrição', es: 'Descripción'),
          ),
        ),
        SwitchListTile(
          key: const ValueKey('server_settings_nickname'),
          contentPadding: EdgeInsets.zero,
          value: node.state?.requireNickname ?? false,
          activeThumbColor: AppColors.neonCyan,
          onChanged: owner ? (value) => node.setRequireNickname(value) : null,
          title: Text(tx(en: 'Ask new members for a name', pt: 'Pedir um nome a quem entrar', es: 'Pedir un nombre a quien entre')),
        ),
        if (owner) ...[
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: const ValueKey('server_settings_save'),
              onPressed: _busy ? null : () => _saveOverview(node),
              child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
            ),
          ),
          const SizedBox(height: 20),
          const Divider(color: AppColors.border),
          const SizedBox(height: 10),
          ListTile(
            key: const ValueKey('srv_config_excluir'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.delete_forever, color: AppColors.neonRed),
            title: Text(
              tx(en: 'Delete server', pt: 'Excluir servidor', es: 'Eliminar servidor'),
              style: const TextStyle(color: AppColors.neonRed, fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              tx(
                en: 'Deletes the server and its invites for everyone. Conversations only exist on devices: anyone can keep a copy.',
                pt: 'Apaga o servidor e os convites para todos. As conversas só existem nos aparelhos: quem quiser guarda uma cópia.',
                es: 'Elimina el servidor y las invitaciones para todos. Las conversaciones solo existen en los dispositivos: cada uno puede guardar una copia.',
              ),
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            onTap: _busy ? null : _deleteServer,
          ),
        ],
      ],
    );
  }

  Widget _invitesTab(ServerNode node) {
    if (!node.can(Permission.createInvite)) {
      return Center(
        child: Text(adminError('ERR_FORBIDDEN'), style: const TextStyle(color: AppColors.textMuted)),
      );
    }
    final invites = _invites;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                key: const ValueKey('invite_valid_days'),
                initialValue: _validDays,
                dropdownColor: AppColors.surfaceElevated,
                decoration: InputDecoration(
                  labelText: tx(en: 'Valid for', pt: 'Vale por', es: 'Vale por'),
                ),
                items: [
                  for (final days in [1, 7, 30, 0])
                    DropdownMenuItem(
                      value: days,
                      child: Text(
                        days == 0
                            ? tx(en: 'No limit', pt: 'Sem prazo', es: 'Sin plazo')
                            : tx(en: '$days day${days == 1 ? '' : 's'}', pt: '$days dia${days == 1 ? '' : 's'}', es: '$days día${days == 1 ? '' : 's'}'),
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _validDays = value ?? 7),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<int>(
                key: const ValueKey('invite_max_uses'),
                initialValue: _maxUses,
                dropdownColor: AppColors.surfaceElevated,
                decoration: InputDecoration(
                  labelText: tx(en: 'Uses', pt: 'Usos', es: 'Usos'),
                ),
                items: [
                  for (final uses in [0, 1, 5, 25, 100])
                    DropdownMenuItem(
                      value: uses,
                      child: Text(uses == 0 ? tx(en: 'Unlimited', pt: 'Sem limite', es: 'Sin límite') : '$uses'),
                    ),
                ],
                onChanged: (value) => setState(() => _maxUses = value ?? 0),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('invite_create'),
          onPressed: _busy ? null : _createInvite,
          icon: const Icon(Icons.link),
          label: Text(tx(en: 'Create invite link', pt: 'Criar link de convite', es: 'Crear enlace de invitación')),
        ),
        if (_created != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.serverBackground, borderRadius: BorderRadius.circular(8)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SelectableText(
                  _created!,
                  key: const ValueKey('invite_created_value'),
                  maxLines: 4,
                  style: const TextStyle(fontFamily: 'monospace', color: AppColors.neonCyan, fontSize: 12),
                ),
                TextButton.icon(
                  onPressed: () => Clipboard.setData(ClipboardData(text: _created!)),
                  icon: const Icon(Icons.copy, size: 16),
                  label: Text(tx(en: 'Copy', pt: 'Copiar', es: 'Copiar')),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                tx(en: 'Active invites', pt: 'Convites ativos', es: 'Invitaciones activas'),
                style: const TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w700),
              ),
            ),
            if (node.can(Permission.revokeInvite) && (invites?.isNotEmpty ?? false))
              TextButton(
                key: const ValueKey('invite_revoke_all'),
                onPressed: () async {
                  final hub = ref.read(serversHubProvider);
                  if (hub == null) return;
                  if (await runAdmin(context, () => hub.revokeAllInvites(widget.server.id))) await _loadInvites();
                },
                child: Text(
                  tx(en: 'Cancel all', pt: 'Cancelar todos', es: 'Cancelar todas'),
                  style: const TextStyle(color: AppColors.neonRed),
                ),
              ),
          ],
        ),
        if (_invitesError != null) Text(_invitesError!, style: const TextStyle(color: AppColors.neonRed)),
        if (invites == null && _invitesError == null)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator(color: AppColors.neonCyan)),
          ),
        if (invites != null && invites.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              tx(en: 'No active invites.', pt: 'Nenhum convite ativo.', es: 'No hay invitaciones activas.'),
              style: const TextStyle(color: AppColors.textMuted),
            ),
          ),
        for (final invite in invites ?? const <ServerInviteInfo>[])
          ListTile(
            key: ValueKey('invite_${invite.hash}'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.link, color: AppColors.textMuted),
            title: Text(
              invite.maxUses == 0 ? tx(en: '${invite.uses} uses', pt: '${invite.uses} usos', es: '${invite.uses} usos') : '${invite.uses}/${invite.maxUses}',
            ),
            subtitle: Text(
              invite.expiresAt == 0
                  ? tx(en: 'No expiry', pt: 'Sem prazo', es: 'Sin plazo')
                  : tx(
                      en: 'Until ${clockOf(invite.expiresAt * 1000)}',
                      pt: 'Até ${clockOf(invite.expiresAt * 1000)}',
                      es: 'Hasta ${clockOf(invite.expiresAt * 1000)}',
                    ),
            ),
            trailing: node.can(Permission.revokeInvite)
                ? IconButton(
                    tooltip: tx(en: 'Cancel invite', pt: 'Cancelar convite', es: 'Cancelar invitación'),
                    icon: const Icon(Icons.link_off, color: AppColors.neonRed),
                    onPressed: () async {
                      final hub = ref.read(serversHubProvider);
                      if (hub == null) return;
                      if (await runAdmin(context, () => hub.revokeInvite(widget.server.id, invite.hash))) await _loadInvites();
                    },
                  )
                : null,
          ),
      ],
    );
  }

  String _memberFilter = '';

  Widget _membersTab(ServerNode node) {
    final aliases = ref.watch(memberAliasesProvider);
    final members =
        [
          for (final member in node.members)
            if (_memberFilter.isEmpty || memberLook(node, member.userId, aliases).name.toLowerCase().contains(_memberFilter.toLowerCase())) member,
        ]..sort((a, b) {
          final rank = node.roleOf(b.userId).index.compareTo(node.roleOf(a.userId).index);
          return rank != 0 ? rank : memberLook(node, a.userId, aliases).name.toLowerCase().compareTo(memberLook(node, b.userId, aliases).name.toLowerCase());
        });
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            key: const ValueKey('server_settings_member_search'),
            onChanged: (value) => setState(() => _memberFilter = value.trim()),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 18),
              hintText: tx(en: 'Find member', pt: 'Procurar membro', es: 'Buscar miembro'),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            tx(
              en: 'Tap a member to change their role, custom role, mute or ban. You can only change people below you.',
              pt: 'Toque num membro para mudar o cargo, o cargo personalizado, silenciar ou banir. Você só mexe em quem está abaixo de você.',
              es: 'Toca un miembro para cambiar su cargo, su cargo personalizado, silenciar o banear. Solo cambias a quien está por debajo de ti.',
            ),
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ),
        Expanded(
          child: ListView(
            children: [
              for (final member in members)
                Builder(
                  builder: (context) {
                    final look = memberLook(node, member.userId, aliases);
                    final role = node.roleOf(member.userId);
                    final custom = node.customRoleOf(member.userId);
                    return ListTile(
                      key: ValueKey('server_settings_member_${member.userId}'),
                      leading: MemberAvatar(userId: member.userId, name: look.name, size: 36, photo: look.photo),
                      title: Text(
                        member.userId == node.myId ? '${look.name} ${tx(en: '(you)', pt: '(você)', es: '(tú)')}' : look.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: memberColor(node, member.userId), fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: roleName(role),
                              style: TextStyle(color: roleColor(role)),
                            ),
                            if (custom != null)
                              TextSpan(
                                text: ' · ${custom.name}',
                                style: TextStyle(color: Color(custom.color)),
                              ),
                          ],
                        ),
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => showMemberProfile(context, node.serverId, member.userId),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _rolesTab(ServerNode node) {
    final manage = node.can(Permission.manageRoles) && node.synced;
    final roles = node.customRoles;
    final counts = <String, int>{};
    for (final member in node.members) {
      final custom = node.customRoleOf(member.userId);
      if (custom != null) counts[custom.id] = (counts[custom.id] ?? 0) + 1;
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      children: [
        Text(
          tx(
            en: 'Custom roles have a name and a color and can open private channels. Moderation powers come from the Owner, Admin and Moderator roles.',
            pt: 'Cargos personalizados têm nome e cor e podem liberar canais privados. Os poderes de moderação vêm dos cargos Dono, Administrador e Moderador.',
            es: 'Los cargos personalizados tienen nombre y color y pueden abrir canales privados. Los poderes de moderación vienen de los cargos Dueño, Administrador y Moderador.',
          ),
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 12),
        if (roles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              tx(en: 'No custom roles yet.', pt: 'Nenhum cargo personalizado ainda.', es: 'Aún no hay cargos personalizados.'),
              style: const TextStyle(color: AppColors.textMuted),
            ),
          ),
        for (final role in roles)
          ListTile(
            key: ValueKey('custom_role_${role.id}'),
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(radius: 10, backgroundColor: Color(role.color)),
            title: Text(
              role.name,
              style: TextStyle(color: Color(role.color), fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              tx(en: '${counts[role.id] ?? 0} member(s)', pt: '${counts[role.id] ?? 0} membro(s)', es: '${counts[role.id] ?? 0} miembro(s)'),
              style: const TextStyle(fontSize: 12),
            ),
            trailing: manage
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: tx(en: 'Edit', pt: 'Editar', es: 'Editar'),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _editRole(node, role),
                      ),
                      IconButton(
                        key: ValueKey('custom_role_delete_${role.id}'),
                        tooltip: tx(en: 'Delete', pt: 'Apagar', es: 'Eliminar'),
                        icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.neonRed),
                        onPressed: () => _deleteRole(node, role),
                      ),
                    ],
                  )
                : null,
          ),
        if (manage && roles.length < CustomRole.maxRoles)
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const ValueKey('custom_role_add'),
              onPressed: () => _editRole(node, null),
              icon: const Icon(Icons.add),
              label: Text(tx(en: 'New role', pt: 'Novo cargo', es: 'Nuevo cargo')),
            ),
          ),
      ],
    );
  }

  Future<void> _editRole(ServerNode node, CustomRole? role) async {
    final name = TextEditingController(text: role?.name ?? '');
    var color = role?.color ?? customRoleColors.first;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialog) => AlertDialog(
          backgroundColor: AppColors.dialogBackground,
          title: Text(role == null ? tx(en: 'New role', pt: 'Novo cargo', es: 'Nuevo cargo') : tx(en: 'Edit role', pt: 'Editar cargo', es: 'Editar cargo')),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const ValueKey('custom_role_name'),
                  controller: name,
                  autofocus: true,
                  maxLength: CustomRole.maxName,
                  onChanged: (_) => setDialog(() {}),
                  decoration: InputDecoration(
                    labelText: tx(en: 'Name', pt: 'Nome', es: 'Nombre'),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in customRoleColors)
                      InkWell(
                        key: ValueKey('custom_role_color_$option'),
                        customBorder: const CircleBorder(),
                        onTap: () => setDialog(() => color = option),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: Color(option),
                            shape: BoxShape.circle,
                            border: Border.all(color: option == color ? Colors.white : Colors.transparent, width: 2),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  name.text.trim().isEmpty ? tx(en: 'Preview', pt: 'Prévia', es: 'Vista previa') : name.text.trim(),
                  style: TextStyle(color: Color(color), fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
            ),
            FilledButton(
              key: const ValueKey('custom_role_save'),
              onPressed: name.text.trim().isEmpty ? null : () => Navigator.pop(dialogContext, true),
              child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
            ),
          ],
        ),
      ),
    );
    final text = name.text;
    name.dispose();
    if (saved != true || !mounted) return;
    await runAdmin(context, () async {
      if (!await node.saveCustomRole(id: role?.id, name: text, color: color)) throw const ServersException('ERR_FORBIDDEN');
    });
  }

  Future<void> _deleteRole(ServerNode node, CustomRole role) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.dialogBackground,
        title: Text(tx(en: 'Delete “${role.name}”?', pt: 'Apagar “${role.name}”?', es: '¿Eliminar “${role.name}”?')),
        content: Text(
          tx(
            en: 'Everyone with this role loses it and the private channels it opened.',
            pt: 'Quem tem este cargo perde o cargo e os canais privados que ele liberava.',
            es: 'Quien tiene este cargo lo pierde junto con los canales privados que abría.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('custom_role_delete_confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.neonRed),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tx(en: 'Delete', pt: 'Apagar', es: 'Eliminar')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await runAdmin(context, () async {
      if (!await node.deleteCustomRole(role.id)) throw const ServersException('ERR_FORBIDDEN');
    });
  }

  Widget _bansTab(ServerNode node) {
    final banned = node.bannedUsers;
    if (banned.isEmpty) {
      return Center(
        child: Text(
          tx(en: 'Nobody is banned.', pt: 'Ninguém está banido.', es: 'Nadie está baneado.'),
          style: const TextStyle(color: AppColors.textMuted),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final userId in banned)
          ListTile(
            key: ValueKey('ban_$userId'),
            contentPadding: EdgeInsets.zero,
            leading: MemberAvatar(userId: userId, name: node.nicknameOf(userId).isEmpty ? userId : node.nicknameOf(userId)),
            title: Text(node.nicknameOf(userId).isEmpty ? '#${userId.substring(0, 6)}' : node.nicknameOf(userId)),
            trailing: node.can(Permission.kick)
                ? TextButton(
                    key: ValueKey('unban_$userId'),
                    onPressed: () {
                      final hub = ref.read(serversHubProvider);
                      if (hub != null) unawaited(runAdmin(context, () => hub.unban(widget.server.id, userId)));
                    },
                    child: Text(tx(en: 'Unban', pt: 'Desbanir', es: 'Desbanear')),
                  )
                : null,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final node = ref.watch(serverNodeProvider(widget.server.id));
    if (node == null) return const SizedBox.shrink();
    return Dialog(
      backgroundColor: AppColors.dialogBackground,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tx(en: 'Server settings', pt: 'Configurações do servidor', es: 'Configuración del servidor'),
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                ],
              ),
            ),
            TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorColor: AppColors.neonCyan,
              labelColor: AppColors.neonCyan,
              unselectedLabelColor: AppColors.textSecondary,
              tabs: [
                Tab(
                  key: const ValueKey('server_settings_tab_overview'),
                  text: tx(en: 'Overview', pt: 'Geral', es: 'General'),
                ),
                Tab(
                  key: const ValueKey('server_settings_tab_members'),
                  text: tx(en: 'Members and roles', pt: 'Membros e cargos', es: 'Miembros y cargos'),
                ),
                Tab(
                  key: const ValueKey('server_settings_tab_roles'),
                  text: tx(en: 'Custom roles', pt: 'Cargos personalizados', es: 'Cargos personalizados'),
                ),
                Tab(
                  key: const ValueKey('server_settings_tab_invites'),
                  text: tx(en: 'Invites', pt: 'Convites', es: 'Invitaciones'),
                ),
                Tab(
                  key: const ValueKey('server_settings_tab_bans'),
                  text: tx(en: 'Bans', pt: 'Banidos', es: 'Baneados'),
                ),
              ],
            ),
            Expanded(child: [_overview, _membersTab, _rolesTab, _invitesTab, _bansTab][_tabs.index](node)),
          ],
        ),
      ),
    );
  }
}

class ConfirmDeleteServerDialog extends StatefulWidget {
  const ConfirmDeleteServerDialog({super.key, required this.serverName});

  final String serverName;

  @override
  State<ConfirmDeleteServerDialog> createState() => _ConfirmDeleteServerDialogState();
}

class _ConfirmDeleteServerDialogState extends State<ConfirmDeleteServerDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final matches = _controller.text.trim() == widget.serverName.trim();
    return AlertDialog(
      backgroundColor: AppColors.dialogBackground,
      title: Text(tx(en: 'Delete ${widget.serverName}?', pt: 'Excluir ${widget.serverName}?', es: '¿Eliminar ${widget.serverName}?')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tx(
              en: 'This cannot be undone. To confirm, type the server name:',
              pt: 'Isso não pode ser desfeito. Para confirmar, digite o nome do servidor:',
              es: 'Esto no se puede deshacer. Para confirmar, escribe el nombre del servidor:',
            ),
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('srv_config_excluir_nome'),
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(hintText: widget.serverName, isDense: true),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        FilledButton(
          key: const ValueKey('srv_config_excluir_ok'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.neonRed),
          onPressed: matches ? () => Navigator.pop(context, true) : null,
          child: Text(tx(en: 'Delete forever', pt: 'Excluir para sempre', es: 'Eliminar para siempre')),
        ),
      ],
    );
  }
}
