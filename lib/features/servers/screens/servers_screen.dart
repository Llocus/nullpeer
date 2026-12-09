import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:async';

import '../../../core/i18n/translations.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/models/message_content.dart';
import '../../chat/providers/chat_providers.dart';
import '../../calls/widgets/device_bar.dart';
import '../../chat/providers/friends_providers.dart';
import '../../home/widgets/account_menus.dart';
import '../widgets/server_profile_editor.dart';
import '../models/server.dart';
import '../protocol/invite_link.dart';
import '../protocol/server_state.dart';
import '../providers/servers_providers.dart';
import '../services/server_node.dart';
import '../services/server_voice.dart';
import '../protocol/certificate.dart';
import '../widgets/media_channel.dart';
import '../widgets/server_admin.dart';
import '../widgets/server_files.dart';
import '../widgets/server_panels.dart';
import '../widgets/voice_room.dart';

String serverError(String code) => switch (code) {
  'ERR_SERVER_NO_KEY' => tx(
    en: 'This device does not have this server yet. Open NullPeer on a device that has it: the key comes over automatically when both are online. You can also open an invite link here.',
    pt: 'Este aparelho ainda não tem este servidor. Abra o NullPeer num aparelho que já tenha: a chave vem sozinha quando os dois estiverem online. Você também pode abrir um link de convite aqui.',
    es: 'Este dispositivo aún no tiene este servidor. Abre NullPeer en un dispositivo que ya lo tenga: la clave llega sola cuando ambos estén en línea. También puedes abrir un enlace de invitación aquí.',
  ),
  'ERR_SERVER_RECEIPT' => tx(
    en: 'The app server sent an invalid membership receipt. Try again later.',
    pt: 'O servidor do app mandou um recibo de entrada inválido. Tente mais tarde.',
    es: 'El servidor de la app envió un recibo de entrada inválido. Inténtalo más tarde.',
  ),
  'ERR_INVITE_INVALID' => tx(
    en: 'This invite is no longer valid: it expired, ran out of uses or was cancelled.',
    pt: 'Este convite não vale mais: venceu, esgotou os usos ou foi cancelado.',
    es: 'Esta invitación ya no es válida: venció, se agotó o fue cancelada.',
  ),
  'ERR_TOO_MANY_SERVERS' => tx(en: 'You have created too many servers.', pt: 'Você já criou servidores demais.', es: 'Has creado demasiados servidores.'),
  'ERR_NETWORK' || 'ERR_TIMEOUT' => tx(
    en: 'Could not do that now. Check your connection and try again.',
    pt: 'Não foi possível agora. Verifique a conexão e tente de novo.',
    es: 'No se pudo ahora. Revisa la conexión e inténtalo de nuevo.',
  ),
  _ => txError(code),
};

Future<String?> showAddServerDialog(BuildContext context, WidgetRef ref, {String link = ''}) => showDialog<String>(
  context: context,
  builder: (_) => _AddServerDialog(link: link),
);

class _AddServerDialog extends ConsumerStatefulWidget {
  const _AddServerDialog({this.link = ''});

  final String link;

  @override
  ConsumerState<_AddServerDialog> createState() => _AddServerDialogState();
}

class _AddServerDialogState extends ConsumerState<_AddServerDialog> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 2, vsync: this, initialIndex: widget.link.isEmpty ? 0 : 1)..addListener(() => setState(() => _error = null));
  final _name = TextEditingController();
  final _description = TextEditingController();
  late final _link = TextEditingController(text: widget.link);
  bool _public = false;
  bool _busy = false;
  String? _error;
  ServerPreview? _preview;

  @override
  void dispose() {
    _tabs.dispose();
    _name.dispose();
    _description.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await action();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error != null) _error = serverError(error);
    });
  }

  Future<void> _create() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = tx(en: 'Give your server a name.', pt: 'Dê um nome ao servidor.', es: 'Ponle un nombre al servidor.'));
      return;
    }
    await _run(() async {
      final (serverId, error) = await ref.read(serversControllerProvider.notifier).create(_name.text, _description.text, public: _public);
      if (error == null && mounted) Navigator.pop(context, serverId);
      return error;
    });
  }

  InviteLink? _invite() {
    final invite = InviteLink.parse(_link.text);
    if (invite == null) {
      setState(
        () => _error = tx(
          en: 'That does not look like an NullPeer invite link.',
          pt: 'Isso não parece um link de convite do NullPeer.',
          es: 'Eso no parece un enlace de invitación de NullPeer.',
        ),
      );
    }
    return invite;
  }

  Future<void> _showPreview() async {
    final invite = _invite();
    if (invite == null) return;
    await _run(() async {
      final (preview, error) = await ref.read(serversControllerProvider.notifier).preview(invite);
      if (preview != null && mounted) setState(() => _preview = preview);
      return error;
    });
  }

  Future<void> _join() async {
    final invite = _invite();
    if (invite == null) return;
    await _run(() async {
      final (serverId, error) = await ref.read(serversControllerProvider.notifier).join(invite);
      if (error == null && mounted) Navigator.pop(context, serverId);
      return error;
    });
  }

  InputDecoration _field(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: AppColors.serverBackground,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide.none),
  );

  Widget _button(String label, Color color, VoidCallback onPressed, Key key) => FilledButton(
    key: key,
    style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(46)),
    onPressed: _busy ? null : onPressed,
    child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(label),
  );

  List<Widget> _createTab() => [
    TextField(
      key: const ValueKey('server_create_name'),
      controller: _name,
      maxLength: 64,
      decoration: _field(tx(en: 'Server name', pt: 'Nome do servidor', es: 'Nombre del servidor')),
      textInputAction: TextInputAction.next,
    ),
    TextField(
      key: const ValueKey('server_create_description'),
      controller: _description,
      maxLength: 512,
      maxLines: 2,
      decoration: _field(tx(en: 'Description (optional)', pt: 'Descrição (opcional)', es: 'Descripción (opcional)')),
    ),
    SwitchListTile(
      key: const ValueKey('server_create_public'),
      contentPadding: EdgeInsets.zero,
      value: _public,
      activeThumbColor: AppColors.neonCyan,
      onChanged: _busy ? null : (value) => setState(() => _public = value),
      title: Text(tx(en: 'Public server', pt: 'Servidor público', es: 'Servidor público')),
      subtitle: Text(
        _public
            ? tx(
                en: 'Anyone with the link joins, no invite needed. There is no secrecy from those who join.',
                pt: 'Qualquer pessoa com o link entra, sem convite. Não há sigilo contra quem entrar.',
                es: 'Cualquiera con el enlace entra, sin invitación. No hay secreto frente a quien entre.',
              )
            : tx(
                en: 'Only people you invite can join (with use and time limits).',
                pt: 'Só entra quem receber um convite seu (com limite de usos e prazo).',
                es: 'Solo entra quien reciba una invitación tuya (con límite de usos y plazo).',
              ),
        style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
      ),
    ),
    const SizedBox(height: 4),
    _button(tx(en: 'Create server', pt: 'Criar servidor', es: 'Crear servidor'), AppColors.cyanSecondary, _create, const ValueKey('server_create_submit')),
  ];

  List<Widget> _joinTab() {
    final preview = _preview;
    return [
      TextField(
        key: const ValueKey('server_join_link'),
        controller: _link,
        decoration: _field(
          tx(en: 'Invite link', pt: 'Link de convite', es: 'Enlace de invitación'),
          hint: '${InviteLink.prefix}...',
        ),
        onChanged: (_) => setState(() {
          _preview = null;
          _error = null;
        }),
      ),
      const SizedBox(height: 10),
      if (preview != null)
        Container(
          key: const ValueKey('server_join_preview'),
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.serverBackground, borderRadius: BorderRadius.circular(8)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(preview.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              if (preview.description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(preview.description, style: const TextStyle(color: AppColors.textSecondary)),
                ),
            ],
          ),
        ),
      const SizedBox(height: 10),
      if (preview == null)
        _button(
          tx(en: 'Preview server', pt: 'Ver o servidor', es: 'Ver el servidor'),
          AppColors.cyanSecondary,
          _showPreview,
          const ValueKey('server_join_preview_button'),
        )
      else
        _button(tx(en: 'Join server', pt: 'Entrar no servidor', es: 'Unirse al servidor'), AppColors.addServer, _join, const ValueKey('server_join_submit')),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.dialogBackground,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    tx(en: 'Your server', pt: 'Seu servidor', es: 'Tu servidor'),
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tx(
                    en: 'A server is where you and your friends get together. Invites are signed and can expire or be revoked.',
                    pt: 'Um servidor é onde você e seus amigos se reúnem. Os convites são assinados e podem vencer ou ser revogados.',
                    es: 'Un servidor es donde tú y tus amigos se reúnen. Las invitaciones están firmadas y pueden vencer o revocarse.',
                  ),
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
                ),
                const SizedBox(height: 8),
                TabBar(
                  controller: _tabs,
                  indicatorColor: AppColors.neonCyan,
                  labelColor: AppColors.neonCyan,
                  unselectedLabelColor: AppColors.textSecondary,
                  tabs: [
                    Tab(
                      key: const ValueKey('server_tab_create'),
                      text: tx(en: 'Create', pt: 'Criar', es: 'Crear'),
                    ),
                    Tab(
                      key: const ValueKey('server_tab_join'),
                      text: tx(en: 'Join with link', pt: 'Entrar com link', es: 'Unirse con enlace'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_tabs.index == 0) ..._createTab() else ..._joinTab(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      _error!,
                      key: const ValueKey('server_dialog_error'),
                      style: const TextStyle(color: Color(0xFFFF8A8A), fontSize: 13),
                    ),
                  ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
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

class ServerView extends ConsumerStatefulWidget {
  const ServerView({super.key, required this.serverId, required this.onLeft, this.onBack});

  final String serverId;
  final VoidCallback onLeft;
  final VoidCallback? onBack;

  @override
  ConsumerState<ServerView> createState() => _ServerViewState();
}

class _ServerViewState extends ConsumerState<ServerView> {
  String? _channel;
  bool _channelOpen = false;
  String? _profileSource;
  bool _channelSearching = false;

  Widget get _backButton => IconButton(
    key: const ValueKey('mobile_back'),
    tooltip: tx(en: 'Back', pt: 'Voltar', es: 'Volver'),
    icon: const Icon(Icons.arrow_back, color: Colors.white),
    onPressed: widget.onBack,
  );

  Widget _withBack(Widget child) => widget.onBack == null
      ? child
      : Stack(
          children: [
            Positioned.fill(child: child),
            Positioned(top: 4, left: 4, child: _backButton),
          ],
        );

  void _notify(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _invite(Server server) async {
    final (link, error) = await ref.read(serversControllerProvider.notifier).invite(server.id, validFor: const Duration(days: 7));
    if (!mounted) return;
    if (link == null) {
      _notify(serverError(error ?? 'ERR_NETWORK'));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => _InviteDialog(server: server, link: link),
    );
  }

  Future<void> _remove(Server server) async {
    final bool? confirmed;
    if (server.owner) {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => ConfirmDeleteServerDialog(serverName: server.name),
      );
    } else {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.dialogBackground,
          title: Text(tx(en: 'Leave server?', pt: 'Sair do servidor?', es: '¿Salir del servidor?')),
          content: Text(tx(en: 'You can rejoin with an invite.', pt: 'Você pode voltar com um convite.', es: 'Puedes volver con una invitación.')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
            ),
            FilledButton(
              key: const ValueKey('server_remove_confirm'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.neonRed),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tx(en: 'Leave', pt: 'Sair', es: 'Salir')),
            ),
          ],
        ),
      );
    }
    if (confirmed != true || !mounted) return;
    final controller = ref.read(serversControllerProvider.notifier);
    final error = server.owner ? await controller.delete(server.id) : await controller.leave(server.id);
    if (!mounted) return;
    if (error != null) {
      _notify(serverError(error));
    } else {
      widget.onLeft();
    }
  }

  void _members() => showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.sidePanel,
    isScrollControlled: true,
    builder: (_) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: MemberList(serverId: widget.serverId),
    ),
  );

  Widget _header(Server server, ServerNode node, {required bool compact}) {
    final prefs = ref.watch(appPreferencesProvider);
    final userId = ref.watch(authControllerProvider).session?.userId ?? '';
    final serverMuted = prefs.serverMuted(userId, server.id);
    final bannerBytes = photoFrom(server.banner);
    return Container(
      height: bannerBytes != null ? 100 : 52,
      decoration: BoxDecoration(
        color: AppColors.sidePanel,
        border: const Border(bottom: BorderSide(color: AppColors.border)),
        image: bannerBytes != null ? DecorationImage(image: ResizeImage(MemoryImage(bannerBytes), width: 1200), fit: BoxFit.cover) : null,
      ),
      child: Container(
        padding: EdgeInsets.only(left: widget.onBack == null ? 16 : 4, right: 4),
        decoration: bannerBytes != null
            ? BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black.withValues(alpha: 0.2), Colors.black.withValues(alpha: 0.85)],
                ),
              )
            : null,
        alignment: bannerBytes != null ? Alignment.bottomCenter : Alignment.center,
        child: Row(
          children: [
            if (widget.onBack != null) _backButton,
            Expanded(
              child: Text(
                server.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
            if (compact)
              IconButton(
                key: const ValueKey('server_members_button'),
                tooltip: tx(en: 'Members', pt: 'Membros', es: 'Miembros'),
                icon: const Icon(Icons.people_alt_outlined, color: AppColors.textMuted, size: 20),
                onPressed: _members,
              ),
            PopupMenuButton<String>(
              key: const ValueKey('server_menu'),
              tooltip: tx(en: 'Server options', pt: 'Opções do servidor', es: 'Opciones del servidor'),
              icon: const Icon(Icons.expand_more_rounded, color: Colors.white),
              color: AppColors.dialogBackground,
              onSelected: (value) => switch (value) {
                'invite' => _invite(server),
                'mute' => setState(() => prefs.setServerMuted(userId, server.id, !serverMuted)),
                'nickname' => showMemberProfile(context, widget.serverId, node.myId),
                'channel' => showChannelDialog(context, node),
                'settings' => showServerSettings(context, server),
                _ => _remove(server),
              },
              itemBuilder: (_) => [
                if (node.can(Permission.createInvite))
                  PopupMenuItem(
                    key: const ValueKey('server_menu_invite'),
                    value: 'invite',
                    child: ListTile(
                      leading: const Icon(Icons.person_add_alt_1, color: AppColors.neonCyan),
                      title: Text(tx(en: 'Invite people', pt: 'Convidar pessoas', es: 'Invitar personas')),
                    ),
                  ),
                PopupMenuItem(
                  key: const ValueKey('server_menu_mute'),
                  value: 'mute',
                  child: ListTile(
                    leading: Icon(
                      serverMuted ? Icons.notifications_off_rounded : Icons.notifications_outlined,
                      color: serverMuted ? AppColors.neonRed : AppColors.neonCyan,
                    ),
                    title: Text(
                      serverMuted
                          ? tx(en: 'Unmute server', pt: 'Desativar mudo do servidor', es: 'Activar sonido del servidor')
                          : tx(en: 'Mute server', pt: 'Silenciar servidor', es: 'Silenciar servidor'),
                    ),
                  ),
                ),
                PopupMenuItem(
                  key: const ValueKey('server_menu_nickname'),
                  value: 'nickname',
                  child: ListTile(
                    leading: const Icon(Icons.account_circle_outlined),
                    title: Text(tx(en: 'My server profile', pt: 'Meu perfil no servidor', es: 'Mi perfil en el servidor')),
                  ),
                ),
                if (node.synced && (node.isOwner || node.myChain != null))
                  PopupMenuItem(
                    key: const ValueKey('server_menu_settings'),
                    value: 'settings',
                    child: ListTile(
                      leading: const Icon(Icons.settings_outlined),
                      title: Text(tx(en: 'Server settings', pt: 'Configurações do servidor', es: 'Configuración del servidor')),
                    ),
                  ),
                if (node.synced && node.can(Permission.manageChannels))
                  PopupMenuItem(
                    value: 'channel',
                    child: ListTile(
                      leading: const Icon(Icons.tag),
                      title: Text(tx(en: 'Create channel', pt: 'Criar canal', es: 'Crear canal')),
                    ),
                  ),
                PopupMenuItem(
                  key: const ValueKey('server_menu_remove'),
                  value: 'remove',
                  child: ListTile(
                    leading: Icon(server.owner ? Icons.delete_outline : Icons.logout, color: AppColors.neonRed),
                    title: Text(
                      server.owner
                          ? tx(en: 'Delete server', pt: 'Apagar servidor', es: 'Eliminar servidor')
                          : tx(en: 'Leave server', pt: 'Sair do servidor', es: 'Salir del servidor'),
                      style: const TextStyle(color: AppColors.neonRed),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _channelHeader(ServerNode node, String channelId, {VoidCallback? onBack, bool members = false}) {
    final channel = node.state?.channel(channelId);
    final prefs = ref.watch(appPreferencesProvider);
    final userId = ref.watch(authControllerProvider).session?.userId ?? '';
    final channelMuted = prefs.channelMuted(userId, widget.serverId, channelId);
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          if (onBack != null) IconButton(icon: const Icon(Icons.arrow_back), onPressed: onBack),
          const SizedBox(width: 8),
          Icon(channel == null ? Icons.tag : channelIcon(channel), color: AppColors.textMuted, size: 20),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  channel?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16),
                ),
                if (onBack != null)
                  Text(
                    ref.watch(serversControllerProvider).byId(widget.serverId)?.name ?? '',
                    key: const ValueKey('channel_header_server'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
                  ),
              ],
            ),
          ),
          if (channel?.kind == ChannelKind.voice)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '${node.voiceIn(channelId).length}/${ServerVoice.maxParticipants}',
                key: const ValueKey('voice_room_count'),
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ),
          if (channel?.kind == ChannelKind.text) ...[
            IconButton(
              key: const ValueKey('srv_chat_buscar'),
              tooltip: tx(en: 'Search channel', pt: 'Pesquisar no canal', es: 'Buscar en el canal'),
              icon: Icon(Icons.search, color: _channelSearching ? Colors.white : AppColors.textMuted, size: 20),
              onPressed: () => setState(() => _channelSearching = !_channelSearching),
            ),
            IconButton(
              key: const ValueKey('channel_mute_button'),
              tooltip: channelMuted
                  ? tx(en: 'Unmute channel', pt: 'Desativar mudo do canal', es: 'Activar sonido del canal')
                  : tx(en: 'Mute channel', pt: 'Silenciar canal', es: 'Silenciar canal'),
              icon: Icon(
                channelMuted ? Icons.notifications_off_rounded : Icons.notifications_outlined,
                color: channelMuted ? AppColors.neonRed : AppColors.textMuted,
                size: 20,
              ),
              onPressed: () {
                prefs.setChannelMuted(userId, widget.serverId, channelId, !channelMuted);
                setState(() {});
              },
            ),
          ],
          IconButton(
            key: const ValueKey('server_files_button'),
            tooltip: tx(en: 'Files', pt: 'Arquivos', es: 'Archivos'),
            icon: const Icon(Icons.folder_outlined, color: AppColors.textMuted, size: 20),
            onPressed: () => showServerFiles(context, widget.serverId),
          ),
          if (members)
            IconButton(
              tooltip: tx(en: 'Members', pt: 'Membros', es: 'Miembros'),
              icon: const Icon(Icons.people_alt_outlined, color: AppColors.textMuted, size: 20),
              onPressed: _members,
            ),
        ],
      ),
    );
  }

  Widget _missingKey(Server server) => ColoredBox(
    color: AppColors.mainBackground,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.key_off_outlined, size: 48, color: AppColors.textMuted),
              const SizedBox(height: 12),
              Text(
                server.name,
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                serverError('ERR_SERVER_NO_KEY'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('server_open_invite'),
                onPressed: () async {
                  final link = await Clipboard.getData(Clipboard.kTextPlain);
                  if (mounted) await showAddServerDialog(context, ref, link: link?.text ?? InviteLink.prefix);
                },
                icon: const Icon(Icons.link),
                label: Text(tx(en: 'Open invite link', pt: 'Abrir link de convite', es: 'Abrir enlace de invitación')),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                key: const ValueKey('server_missing_remove'),
                onPressed: () => _remove(server),
                icon: Icon(server.owner ? Icons.delete_outline : Icons.logout, color: AppColors.neonRed),
                label: Text(
                  server.owner
                      ? tx(en: 'Delete server', pt: 'Apagar servidor', es: 'Eliminar servidor')
                      : tx(en: 'Leave server', pt: 'Sair do servidor', es: 'Salir del servidor'),
                  style: const TextStyle(color: AppColors.neonRed),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    ref.watch(serversTickProvider);
    final hub = ref.watch(serversHubProvider);
    final server = ref.watch(serversControllerProvider).byId(widget.serverId);
    if (hub == null || server == null) {
      return _withBack(
        ColoredBox(
          key: const ValueKey('server_connecting'),
          color: AppColors.mainBackground,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(color: AppColors.neonCyan),
                const SizedBox(height: 16),
                Text(
                  server?.name ?? '',
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  tx(en: 'Connecting…', pt: 'Conectando…', es: 'Conectando…'),
                  style: const TextStyle(color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final node = hub.node(widget.serverId);
    if (node == null) return _withBack(_missingKey(server));
    final textChannels = node.channels.where((channel) => channel.kind == ChannelKind.text && node.canRead(channel.id)).toList();
    final readable = node.channels.where((channel) => node.canRead(channel.id)).map((channel) => channel.id).toSet();
    final selected = readable.contains(_channel) ? _channel : textChannels.firstOrNull?.id;
    final selectedVoice = selected != null && node.state?.channel(selected)?.kind == ChannelKind.voice;
    final session = ref.watch(authControllerProvider.select((auth) => auth.session));
    final own = ref.watch(ownIdentityProvider);
    if (session != null && node.synced) {
      final prefs = ref.read(appPreferencesProvider);
      final source =
          '${own.name}|${own.profile.photo.length}|${own.profile.updatedAt}|${prefs.serverUseAccountProfile(session.userId, widget.serverId)}|${prefs.serverUseAccountPhoto(session.userId, widget.serverId)}';
      if (source != _profileSource) {
        _profileSource = source;
        scheduleMicrotask(() => syncServerProfile(node, prefs, session.userId, own));
      }
    }
    Widget sidebar({required bool compact}) => ColoredBox(
      color: AppColors.sidePanel,
      child: Column(
        children: [
          _header(server, node, compact: compact),
          Expanded(
            child: ChannelList(
              serverId: widget.serverId,
              selected: compact ? null : selected,
              onSelect: (id) => setState(() {
                _channel = id;
                _channelOpen = true;
                _channelSearching = false;
              }),
            ),
          ),
          if (compact) const VoiceConnectedBar() else ...[const ConnectedStrip(), ServerProfileBar(serverId: widget.serverId)],
        ],
      ),
    );
    Widget chat({VoidCallback? onBack, bool members = false}) => selected == null
        ? const SizedBox.shrink()
        : Column(
            children: [
              _channelHeader(node, selected, onBack: onBack, members: members),
              Expanded(
                child: selectedVoice
                    ? VoiceRoomView(
                        key: ValueKey('voice_$selected'),
                        serverId: widget.serverId,
                        channelId: selected,
                        onInvite: node.can(Permission.createInvite) ? () => _invite(server) : null,
                      )
                    : node.state?.channel(selected)?.kind == ChannelKind.media
                    ? MediaChannelView(key: ValueKey('media_$selected'), serverId: widget.serverId, channelId: selected)
                    : ChannelChat(
                        key: ValueKey('chat_$selected'),
                        serverId: widget.serverId,
                        channelId: selected,
                        searching: _channelSearching,
                        onCloseSearch: () => setState(() => _channelSearching = false),
                      ),
              ),
            ],
          );
    return ColoredBox(
      color: AppColors.mainBackground,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 1000) {
            return Row(
              children: [
                SizedBox(width: 240, child: sidebar(compact: false)),
                Expanded(child: chat()),
                Container(
                  width: 240,
                  color: AppColors.sidePanel,
                  child: MemberList(serverId: widget.serverId),
                ),
              ],
            );
          }
          if (constraints.maxWidth >= 640) {
            return Row(
              children: [
                SizedBox(width: 240, child: sidebar(compact: false)),
                Expanded(child: chat(members: true)),
              ],
            );
          }
          if (_channelOpen && selected != null) {
            return PopScope(
              canPop: false,
              onPopInvokedWithResult: (popped, _) {
                if (!popped) setState(() => _channelOpen = false);
              },
              child: chat(onBack: () => setState(() => _channelOpen = false), members: true),
            );
          }
          return sidebar(compact: true);
        },
      ),
    );
  }
}

class _InviteDialog extends ConsumerWidget {
  const _InviteDialog({required this.server, required this.link});

  final Server server;
  final String link;

  void _shareToFriend(BuildContext context, WidgetRef ref) {
    final friends = ref.read(friendsProvider).friends;
    if (friends.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tx(en: 'No friends added yet.', pt: 'Nenhum amigo adicionado ainda.', es: 'Aún no hay amigos añadidos.')),
        ),
      );
      return;
    }
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.dialogBackground,
        title: Text(tx(en: 'Send invite to…', pt: 'Enviar convite para…', es: 'Enviar invitación a…')),
        content: SizedBox(
          width: 300,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: friends.length,
            itemBuilder: (context, index) {
              final friend = friends[index];
              return ListTile(
                title: Text(friend.displayName, style: const TextStyle(color: Colors.white)),
                subtitle: Text(friend.handle, style: const TextStyle(color: AppColors.textMuted)),
                trailing: const Icon(Icons.send_rounded, color: AppColors.neonCyan, size: 18),
                onTap: () {
                  Navigator.pop(dialogContext);
                  ref
                      .read(chatControllerProvider.notifier)
                      .sendContent(
                        friend.id,
                        ServerInviteContent(serverId: server.id, serverName: server.name, inviteUrl: link, description: server.description, icon: server.icon),
                      );
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(tx(en: 'Invite sent!', pt: 'Convite enviado!', es: '¡Invitación enviada!')),
                      backgroundColor: AppColors.neonCyan,
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AlertDialog(
      backgroundColor: AppColors.dialogBackground,
      title: Text(tx(en: 'Invite to ${server.name}', pt: 'Convite para ${server.name}', es: 'Invitación a ${server.name}')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tx(
              en: 'Valid for 7 days. Whoever has this link can join and read the server, so share it privately.',
              pt: 'Vale por 7 dias. Quem tiver este link entra e lê o servidor, então compartilhe em privado.',
              es: 'Vale por 7 días. Quien tenga este enlace entra y lee el servidor, así que compártelo en privado.',
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.serverBackground, borderRadius: BorderRadius.circular(8)),
            child: SelectableText(
              link,
              key: const ValueKey('server_invite_value'),
              style: const TextStyle(fontFamily: 'monospace', color: AppColors.neonCyan),
            ),
          ),
        ],
      ),
      actions: [
        TextButton.icon(
          onPressed: () => _shareToFriend(context, ref),
          icon: const Icon(Icons.send_rounded, size: 18),
          label: Text(tx(en: 'Send to friend', pt: 'Enviar a amigo', es: 'Enviar a amigo')),
        ),
        TextButton.icon(
          onPressed: () => Clipboard.setData(ClipboardData(text: link)),
          icon: const Icon(Icons.copy),
          label: Text(tx(en: 'Copy', pt: 'Copiar', es: 'Copiar')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tx(en: 'Done', pt: 'Pronto', es: 'Listo')),
        ),
      ],
    );
  }
}
