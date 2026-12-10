import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../activities/widgets/activity_card.dart';
import '../../calls/widgets/device_bar.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/providers/expression_providers.dart';
import '../../chat/services/emoji_shortcuts.dart';
import '../../chat/services/gif_service.dart';
import '../../chat/models/message_content.dart';
import '../../chat/services/media_service.dart';
import '../../chat/services/voice_recorder.dart';
import '../../chat/utils/chat_time.dart';
import '../../chat/widgets/attachments.dart';
import '../../chat/widgets/desktop_drop_zone.dart';
import '../../chat/widgets/confirm_link.dart';
import '../../chat/widgets/expressive_flyout.dart';
import '../../chat/widgets/emoji_mix_bar.dart';
import '../../chat/widgets/expressive_messages.dart';
import '../../chat/widgets/expressive_panel.dart';
import '../../chat/widgets/link_safety.dart';
import '../../chat/widgets/rich_content.dart';
import '../../chat/widgets/swipe_to_reply.dart';
import '../../chat/widgets/message_row.dart' show showFullEmojiPicker;
import '../models/server.dart';
import '../protocol/certificate.dart';
import '../protocol/server_state.dart';
import '../providers/servers_providers.dart';
import '../services/server_node.dart';
import '../services/servers_hub.dart';
import 'member_avatar.dart';
import 'server_admin.dart';
import 'voice_room.dart';

export 'member_avatar.dart';

String clockOf(int millis) {
  final time = DateTime.fromMillisecondsSinceEpoch(millis);
  final now = DateTime.now();
  final hour = '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  if (time.year == now.year && time.month == now.month && time.day == now.day) return hour;
  return '${time.day.toString().padLeft(2, '0')}/${time.month.toString().padLeft(2, '0')} $hour';
}

IconData channelIcon(ServerChannel channel) => channel.restricted
    ? Icons.lock_outline_rounded
    : switch (channel.kind) {
        ChannelKind.text => Icons.tag,
        ChannelKind.voice => Icons.volume_up_rounded,
        ChannelKind.media => Icons.video_library_outlined,
      };

String channelKindTitle(ChannelKind kind) => switch (kind) {
  ChannelKind.text => tx(en: 'Text channels', pt: 'Canais de texto', es: 'Canales de texto'),
  ChannelKind.voice => tx(en: 'Voice rooms', pt: 'Salas de voz', es: 'Salas de voz'),
  ChannelKind.media => tx(en: 'Media channels', pt: 'Canais de mídia', es: 'Canales de medios'),
};

class ChannelList extends ConsumerStatefulWidget {
  const ChannelList({super.key, required this.serverId, required this.selected, required this.onSelect});

  final String serverId;
  final String? selected;
  final ValueChanged<String> onSelect;

  @override
  ConsumerState<ChannelList> createState() => _ChannelListState();
}

class _ChannelListState extends ConsumerState<ChannelList> {
  final Set<String> _collapsed = {};

  Future<void> _renameCategory(ServerNode node, String category) async {
    final controller = TextEditingController(text: category);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.dialogBackground,
        title: Text(tx(en: 'Rename category', pt: 'Renomear categoria', es: 'Renombrar categoría')),
        content: TextField(
          key: const ValueKey('category_name'),
          controller: controller,
          autofocus: true,
          maxLength: ServerChannel.maxName,
          decoration: InputDecoration(
            labelText: tx(en: 'Category name', pt: 'Nome da categoria', es: 'Nombre de la categoría'),
          ),
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('category_save'),
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty || name.trim() == category || !mounted) return;
    await runAdmin(context, () async {
      if (!await node.renameCategory(category, name)) throw const ServersException('ERR_FORBIDDEN');
    });
  }

  @override
  Widget build(BuildContext context) {
    final node = ref.watch(serverNodeProvider(widget.serverId));
    if (node == null) return const SizedBox.shrink();
    final readable = node.channels.where((channel) => node.canRead(channel.id)).toList();
    final manage = node.can(Permission.manageChannels) && node.synced;
    final groups = <String, List<ServerChannel>>{};
    for (final kind in ChannelKind.values) {
      final loose = readable.where((channel) => channel.category.isEmpty && channel.kind == kind).toList();
      if (loose.isNotEmpty) groups['\u0000${kind.name}'] = loose;
    }
    for (final channel in readable.where((channel) => channel.category.isNotEmpty)) {
      (groups[channel.category] ??= []).add(channel);
    }
    Widget header(String key, List<ServerChannel> channels) {
      final loose = key.startsWith('\u0000');
      final kinds = channels.map((channel) => channel.kind).toSet();
      final label = loose ? channelKindTitle(channels.first.kind) : key;
      final collapsed = _collapsed.contains(key);
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 4, 2),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                key: ValueKey('server_category_${loose ? channels.first.kind.name : key}'),
                borderRadius: BorderRadius.circular(4),
                onTap: () => setState(() => collapsed ? _collapsed.remove(key) : _collapsed.add(key)),
                onLongPress: manage && !loose ? () => _renameCategory(node, key) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(collapsed ? Icons.chevron_right : Icons.expand_more, size: 16, color: AppColors.textSecondary),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Text(
                          label.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (manage && !loose)
              IconButton(
                key: ValueKey('server_category_rename_$key'),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: tx(en: 'Rename category', pt: 'Renomear categoria', es: 'Renombrar categoría'),
                icon: Icon(Icons.edit_outlined, size: 15, color: AppColors.textSecondary),
                onPressed: () => _renameCategory(node, key),
              ),
            if (manage)
              IconButton(
                key: ValueKey('server_add_channel_${loose ? channels.first.kind.name : key}'),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: tx(en: 'Create channel', pt: 'Criar canal', es: 'Crear canal'),
                icon: Icon(Icons.add, size: 18, color: AppColors.textSecondary),
                onPressed: () => showChannelDialog(context, node, kind: kinds.length == 1 ? kinds.first : null, category: loose ? '' : key),
              ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        if (!node.synced)
          Container(
            key: const ValueKey('server_waiting_sync'),
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.surfaceElevated, borderRadius: BorderRadius.circular(8)),
            child: Row(
              children: [
                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neonCyan)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tx(
                      en: 'Waiting for a member to come online to bring the channels and messages.',
                      pt: 'Esperando um membro ficar online para trazer os canais e mensagens.',
                      es: 'Esperando que un miembro se conecte para traer los canales y mensajes.',
                    ),
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        if (manage && groups.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: OutlinedButton.icon(
              key: const ValueKey('server_add_channel'),
              onPressed: () => showChannelDialog(context, node),
              icon: const Icon(Icons.add),
              label: Text(tx(en: 'Create channel', pt: 'Criar canal', es: 'Crear canal')),
            ),
          ),
        for (final entry in groups.entries) ...[
          header(entry.key, entry.value),
          if (!_collapsed.contains(entry.key))
            for (final channel in entry.value) ...[
              _ChannelTile(
                key: ValueKey('server_channel_${channel.id}'),
                icon: channelIcon(channel),
                name: channel.name,
                selected: widget.selected == channel.id,
                unread: node.unread(channel.id),
                onTap: () => widget.onSelect(channel.id),
                onEdit: manage ? () => showChannelDialog(context, node, channel: channel) : null,
              ),
              if (channel.kind == ChannelKind.voice) VoiceParticipantList(serverId: widget.serverId, channelId: channel.id),
            ],
        ],
      ],
    );
  }
}

class _ChannelTile extends StatelessWidget {
  const _ChannelTile({super.key, required this.icon, required this.name, required this.selected, required this.unread, required this.onTap, this.onEdit});

  final IconData icon;
  final String name;
  final bool selected;
  final int unread;
  final VoidCallback onTap;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final bright = selected || unread > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: selected ? AppColors.surfaceElevated : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          onLongPress: onEdit,
          onSecondaryTap: onEdit,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              children: [
                Icon(icon, size: 18, color: AppColors.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: bright ? AppColors.textPrimary : AppColors.textSecondary,
                      fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (onEdit != null && selected)
                  InkWell(
                    onTap: onEdit,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.settings_outlined, size: 16, color: AppColors.textMuted),
                    ),
                  ),
                if (unread > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: AppColors.neonRed, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      unread > 99 ? '99+' : '$unread',
                      style: TextStyle(color: AppColors.textPrimary, fontSize: 11, fontWeight: FontWeight.w700),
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

class MemberList extends ConsumerWidget {
  const MemberList({super.key, required this.serverId});

  final String serverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final node = ref.watch(serverNodeProvider(serverId));
    if (node == null) return const SizedBox.shrink();
    final members = node.members;
    final aliases = ref.watch(memberAliasesProvider);
    final groups = <String, List<ServerMember>>{};
    for (final m in members) {
      final role = node.roleOf(m.userId);
      final key = m.owner
          ? 'owner'
          : (role == ServerRole.admin ? 'admin' : (role == ServerRole.moderator ? 'moderator' : (m.online ? 'connected' : 'no_direct')));
      groups.putIfAbsent(key, () => []).add(m);
    }
    String title(String k) => switch (k) {
      'owner' => tx(en: 'OWNER', pt: 'DONO', es: 'DUEÑO'),
      'admin' => 'ADMIN',
      'moderator' => tx(en: 'MODERATORS', pt: 'MODERADORES', es: 'MODERADORES'),
      'connected' => tx(en: 'CONNECTED', pt: 'CONECTADOS', es: 'CONECTADOS'),
      _ => tx(en: 'NO DIRECT CONNECTION', pt: 'SEM CONEXÃO DIRETA', es: 'SIN CONEXIÓN DIRECTA'),
    };
    const order = ['owner', 'admin', 'moderator', 'connected', 'no_direct'];
    Widget section(String label, List<ServerMember> list) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
          child: Text(
            '$label — ${list.length}',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.5),
          ),
        ),
        for (final member in list)
          InkWell(
            key: ValueKey('server_member_${member.userId}'),
            onTap: () => showMemberProfile(context, serverId, member.userId),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Opacity(
                opacity: member.online ? 1 : 0.5,
                child: Row(
                  children: [
                    MemberAvatar(
                      userId: member.userId,
                      name: memberLook(node, member.userId, aliases).name,
                      size: 32,
                      online: member.online,
                      photo: member.photoBytes,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        member.userId == node.myId
                            ? '${memberLook(node, member.userId, aliases).name} ${tx(en: '(you)', pt: '(você)', es: '(tú)')}'
                            : memberLook(node, member.userId, aliases).name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: memberColor(node, member.userId),
                          fontStyle: aliases.containsKey(member.userId) ? FontStyle.italic : FontStyle.normal,
                        ),
                      ),
                    ),
                    if (member.owner)
                      Tooltip(
                        message: tx(en: 'Owner', pt: 'Dono', es: 'Dueño'),
                        child: const Icon(Icons.star_rounded, color: Color(0xFFFAA61A), size: 16),
                      )
                    else if (node.roleOf(member.userId) != ServerRole.member)
                      Tooltip(
                        message: roleName(node.roleOf(member.userId)),
                        child: Icon(
                          Icons.shield_outlined,
                          color: node.roleOf(member.userId) == ServerRole.admin ? const Color(0xFFE67E22) : AppColors.neonCyan,
                          size: 16,
                        ),
                      ),
                    if (node.mutedUntil(member.userId) != null)
                      Padding(
                        padding: EdgeInsets.only(left: 4),
                        child: Icon(Icons.volume_off_rounded, color: AppColors.textMuted, size: 14),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    return ListView(
      key: const ValueKey('srv_membros_lista'),
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        for (final k in order)
          if (groups[k] != null && groups[k]!.isNotEmpty) section(title(k), groups[k]!),
      ],
    );
  }
}

class _ChannelSearchBar extends StatelessWidget {
  const _ChannelSearchBar({
    required this.controller,
    required this.focusNode,
    required this.total,
    required this.index,
    required this.onChanged,
    required this.onNext,
    required this.onPrevious,
    required this.onClose,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final int total;
  final int index;
  final ValueChanged<String> onChanged;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.mainBackground,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            IconButton(
              tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
              icon: Icon(Icons.arrow_back, color: AppColors.textPrimary, size: 20),
              onPressed: onClose,
            ),
            Expanded(
              child: TextField(
                key: const ValueKey('srv_chat_pesquisa'),
                controller: controller,
                focusNode: focusNode,
                onChanged: onChanged,
                onSubmitted: (_) => onNext(),
                style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
                cursorColor: AppColors.neonCyan,
                decoration: InputDecoration(
                  hintText: tx(en: 'Search in channel...', pt: 'Pesquisar no canal...', es: 'Buscar en el canal...'),
                  hintStyle: TextStyle(color: AppColors.textSecondary),
                  border: InputBorder.none,
                ),
              ),
            ),
            if (controller.text.isNotEmpty) Text(total == 0 ? '0/0' : '${index + 1}/$total', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
            IconButton(
              tooltip: tx(en: 'Older', pt: 'Anterior', es: 'Anterior'),
              icon: Icon(Icons.keyboard_arrow_up, color: AppColors.textMuted),
              onPressed: total == 0 ? null : onNext,
            ),
            IconButton(
              tooltip: tx(en: 'Newer', pt: 'Próximo', es: 'Siguiente'),
              icon: Icon(Icons.keyboard_arrow_down, color: AppColors.textMuted),
              onPressed: total == 0 ? null : onPrevious,
            ),
          ],
        ),
      ),
    );
  }
}

String _formatClock(Duration duration) {
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

class ChannelChat extends ConsumerStatefulWidget {
  const ChannelChat({super.key, required this.serverId, required this.channelId, this.searching = false, this.onCloseSearch});

  final String serverId;
  final String channelId;
  final bool searching;
  final VoidCallback? onCloseSearch;

  @override
  ConsumerState<ChannelChat> createState() => _ChannelChatState();
}

class _ChannelChatState extends ConsumerState<ChannelChat> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _attachButtonKey = GlobalKey();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final Map<String, GlobalKey> _messageKeys = {};

  ServerMessage? _replying;
  ServerMessage? _editing;
  bool _sending = false;
  bool _emojis = false;
  Timer? _slowTimer;
  VoiceRecorder? _recorder;
  Timer? _recordingTicker;
  String? _mentionQuery;
  List<EmojiCandidate> _emojiCandidates = const [];

  int _hitIndex = 0;
  List<String> _hitIds = const [];

  static const _quickReactions = ['👍', '❤️', '😂', '😮', '😢', '🎉'];

  bool get _isRecording => _recorder?.recording ?? false;

  @override
  void initState() {
    super.initState();
    _input.addListener(_handleInputChanged);
  }

  void _handleInputChanged() {
    final currentText = _input.text;
    if (currentText.contains(':')) {
      final processed = EmojiShortcuts.process(_input.value);
      if (processed.text != currentText) {
        _input.value = processed;
        return;
      }
      final candidates = EmojiShortcuts.findCandidates(_input.value);
      if (_emojiCandidates.length != candidates.length || !listEquals(_emojiCandidates.map((c) => c.name).toList(), candidates.map((c) => c.name).toList())) {
        setState(() => _emojiCandidates = candidates);
      }
    } else if (_emojiCandidates.isNotEmpty) {
      setState(() => _emojiCandidates = const []);
    }

    final query = _activeMentionQuery();
    if (query != _mentionQuery) {
      setState(() => _mentionQuery = query);
    }
  }

  @override
  void didUpdateWidget(ChannelChat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searching && !oldWidget.searching) {
      _searchFocus.requestFocus();
    } else if (!widget.searching && oldWidget.searching) {
      _searchController.clear();
      _hitIds = const [];
      _hitIndex = 0;
    }
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _recordingTicker?.cancel();
    unawaited(_recorder?.dispose());
    _input.removeListener(_handleInputChanged);
    _input.dispose();
    _focus.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  String? _activeMentionQuery() {
    final text = _input.text;
    final selection = _input.selection;
    final cursor = selection.baseOffset;
    if (cursor <= 0 || cursor > text.length) return null;
    final prefix = text.substring(0, cursor);
    final lastAt = prefix.lastIndexOf('@');
    if (lastAt == -1) return null;
    final candidate = prefix.substring(lastAt + 1);
    if (candidate.contains(' ') || candidate.contains('\n')) return null;
    return candidate.toLowerCase();
  }

  void _applyMention(ServerMember member, String query, String displayName) {
    final text = _input.text;
    final selection = _input.selection;
    final cursor = selection.baseOffset;
    if (cursor < 0 || cursor > text.length) return;
    final prefix = text.substring(0, cursor);
    final lastAt = prefix.lastIndexOf('@');
    if (lastAt == -1) return;
    final newPrefix = '${prefix.substring(0, lastAt)}@$displayName ';
    final rest = text.substring(cursor);
    _input.value = TextEditingValue(
      text: '$newPrefix$rest',
      selection: TextSelection.collapsed(offset: newPrefix.length),
    );
    _focus.requestFocus();
    setState(() => _mentionQuery = null);
  }

  Widget _emojiSuggestionsPopup() {
    if (_emojiCandidates.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('server_emoji_suggestions'),
      height: 42,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _emojiCandidates.length,
        separatorBuilder: (_, _) => const SizedBox(width: 4),
        itemBuilder: (context, index) {
          final candidate = _emojiCandidates[index];
          return InkWell(
            key: ValueKey('server_emoji_${candidate.name}'),
            borderRadius: BorderRadius.circular(6),
            onTap: () {
              _input.value = EmojiShortcuts.applyCandidate(_input.value, candidate);
              setState(() => _emojiCandidates = const []);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(candidate.emoji, style: const TextStyle(fontSize: 18)),
                  const SizedBox(width: 4),
                  Text(':${candidate.name}:', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _onSearchChanged(List<ServerMessage> messages, String query) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) {
      setState(() {
        _hitIds = const [];
        _hitIndex = 0;
      });
      return;
    }
    final hits = <String>[];
    for (final m in messages) {
      if ((m.text ?? '').toLowerCase().contains(clean)) {
        hits.add(m.id);
      }
    }
    setState(() {
      _hitIds = hits;
      _hitIndex = 0;
    });
    if (hits.isNotEmpty) _scrollToHit(hits[0]);
  }

  void _nextHit() {
    if (_hitIds.isEmpty) return;
    setState(() => _hitIndex = (_hitIndex + 1) % _hitIds.length);
    _scrollToHit(_hitIds[_hitIndex]);
  }

  void _prevHit() {
    if (_hitIds.isEmpty) return;
    setState(() => _hitIndex = (_hitIndex - 1 + _hitIds.length) % _hitIds.length);
    _scrollToHit(_hitIds[_hitIndex]);
  }

  void _scrollToHit(String id) {
    final ctx = _messageKeys[id]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, alignment: 0.3, duration: const Duration(milliseconds: 200));
    }
  }

  String? _blocked(ServerNode node) {
    if (!node.synced) return null;
    final until = node.mutedUntil(node.myId);
    if (until != null) {
      return tx(
        en: 'You are muted in this server until ${clockOf(until * 1000)}.',
        pt: 'Você está silenciado neste servidor até ${clockOf(until * 1000)}.',
        es: 'Estás silenciado en este servidor hasta ${clockOf(until * 1000)}.',
      );
    }
    if (!node.canWrite(widget.channelId)) {
      return tx(
        en: 'Waiting for the key of this private channel from a member who has it.',
        pt: 'Esperando a chave deste canal privado de um membro que já tenha.',
        es: 'Esperando la clave de este canal privado de un miembro que la tenga.',
      );
    }
    return null;
  }

  Future<void> _attach(ServerNode node) async {
    if (_sending) return;
    final source = await showAttachmentMenu(context, _attachButtonKey, allowViewOnce: false, allowActivity: true);
    if (source == null || !mounted) return;
    if (source == AttachmentSource.poll || source == AttachmentSource.location || source == AttachmentSource.contact) {
      final MessageContent? content = switch (source) {
        AttachmentSource.poll => await showCreatePoll(context),
        AttachmentSource.location => await showShareLocation(context, allowLive: false),
        _ => await showShareContact(context, excludeId: node.myId),
      };
      if (content != null && mounted) await node.send(widget.channelId, content: content);
      return;
    }
    if (source == AttachmentSource.activity) {
      await showActivityPicker(context, ref, ServerNode.activityConversation(widget.serverId, widget.channelId));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final List<PreparedFile> files;
    try {
      files = await pickAttachments(context, source);
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
      return;
    }
    if (files.isEmpty || !mounted) return;
    await sendFiles(node, files);
  }

  Future<void> sendFiles(ServerNode node, List<PreparedFile> files, {String? caption}) async {
    final messenger = ScaffoldMessenger.of(context);
    final media = ref.read(mediaServiceProvider);
    final fromInput = caption == null;
    final text = caption ?? _input.text.trim();
    setState(() => _sending = true);
    try {
      for (final (index, file) in files.indexed) {
        final attachment = await media.upload(file);
        final last = index == files.length - 1;
        await node.send(widget.channelId, text: last ? text : '', attachment: attachment, replyTo: index == 0 ? _replying?.id ?? '' : '');
      }
      if (mounted) {
        if (fromInput) _input.clear();
        setState(() => _replying = null);
      }
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _send(ServerNode node) async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    final wait = node.slowModeWait(widget.channelId);
    if (wait > Duration.zero) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tx(
              en: 'Slow mode: wait ${wait.inSeconds + 1}s to send again.',
              pt: 'Modo lento: espere ${wait.inSeconds + 1}s para enviar de novo.',
              es: 'Modo lento: espera ${wait.inSeconds + 1}s para enviar de nuevo.',
            ),
          ),
        ),
      );
      _slowTimer?.cancel();
      _slowTimer = Timer(wait, () {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() => _sending = true);
    final editing = _editing;
    final result = editing != null
        ? await node.edit(widget.channelId, editing.id, text)
        : await node.send(widget.channelId, text: text, replyTo: _replying?.id ?? '');
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (result != null) {
        _input.clear();
        _replying = null;
        _editing = null;
      }
    });
    _focus.requestFocus();
  }

  Future<void> _startRecording() async {
    final messenger = ScaffoldMessenger.of(context);
    final recorder = _recorder ??= VoiceRecorder();
    final RecorderFailure? failure;
    try {
      failure = await recorder.start();
    } on Exception {
      messenger.showSnackBar(
        SnackBar(
          content: Text(tx(en: 'Recording failed', pt: 'Falha na gravação', es: 'Error al grabar')),
          backgroundColor: AppColors.neonRed,
        ),
      );
      return;
    }
    if (failure != null) {
      final msg = failure == RecorderFailure.permission
          ? tx(
              en: 'Allow microphone access to record voice messages.',
              pt: 'Permita o acesso ao microfone para gravar mensagens de voz.',
              es: 'Permite el acceso al micrófono para grabar mensajes de voz.',
            )
          : tx(
              en: 'Voice recording is not available on this device.',
              pt: 'A gravação de voz não está disponível neste aparelho.',
              es: 'La grabación de voz no está disponible en este dispositivo.',
            );
      messenger.showSnackBar(SnackBar(content: Text(msg), backgroundColor: AppColors.neonRed));
      return;
    }
    _recordingTicker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      if (recorder.elapsed >= VoiceRecorder.maxDuration) {
        final node = ref.read(serverNodeProvider(widget.serverId));
        if (node != null) _finishRecording(node);
      } else {
        setState(() {});
      }
    });
    if (mounted) setState(() {});
  }

  Future<void> _finishRecording(ServerNode node) async {
    _recordingTicker?.cancel();
    final file = await _recorder?.stop();
    if (mounted) setState(() {});
    if (file != null && mounted) {
      await sendFiles(node, [file]);
    }
  }

  Future<void> _cancelRecording() async {
    _recordingTicker?.cancel();
    await _recorder?.cancel();
    if (mounted) setState(() {});
  }

  void _insert(String emoji) {
    final selection = _input.selection;
    final start = selection.isValid ? selection.start : _input.text.length;
    final end = selection.isValid ? selection.end : _input.text.length;
    _input.value = TextEditingValue(
      text: _input.text.replaceRange(start, end, emoji),
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  void _backspace() {
    final selection = _input.selection;
    final text = _input.text;
    if (selection.isValid && !selection.isCollapsed) {
      _input.value = TextEditingValue(
        text: text.replaceRange(selection.start, selection.end, ''),
        selection: TextSelection.collapsed(offset: selection.start),
      );
      return;
    }
    final end = selection.isValid ? selection.end : text.length;
    if (end == 0) return;
    final start = end - text.substring(0, end).characters.last.length;
    _input.value = TextEditingValue(
      text: text.replaceRange(start, end, ''),
      selection: TextSelection.collapsed(offset: start),
    );
  }

  Future<void> _sendGif(ServerNode node, GifResult gif) async {
    setState(() => _emojis = false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    try {
      final bytes = await ref.read(gifServiceProvider).full(gif);
      final prepared = await PreparedFile.prepare(bytes, 'gif.gif', asImage: true);
      final attachment = await ref.read(mediaServiceProvider).upload(prepared);
      await node.send(
        widget.channelId,
        attachment: attachment,
        content: GifContent(title: gif.title),
      );
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendSticker(ServerNode node, StickerPick sticker) async {
    setState(() => _emojis = false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    try {
      switch (sticker) {
        case BuiltinPick(:final id):
          await node.send(widget.channelId, content: StickerContent(builtin: id));
        case SavedPick(:final sticker):
          await node.send(widget.channelId, attachment: sticker.attachment, content: const StickerContent());
        case KitchenPick(:final mix):
          await node.send(widget.channelId, attachment: await kitchenAttachment(ref, mix), content: const StickerContent());
      }
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  List<Widget> _recordingRow(ServerNode node) {
    final elapsed = _recorder?.elapsed ?? Duration.zero;
    return [
      IconButton(
        key: const ValueKey('server_record_cancel'),
        tooltip: tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
        onPressed: _cancelRecording,
        icon: const Icon(Icons.delete, color: Colors.redAccent),
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            children: [
              AnimatedOpacity(
                opacity: elapsed.inSeconds.isEven ? 1 : 0,
                duration: const Duration(milliseconds: 500),
                child: const Icon(Icons.circle, color: Colors.redAccent, size: 12),
              ),
              const SizedBox(width: 10),
              Text(
                _formatClock(elapsed),
                key: const ValueKey('server_record_timer'),
                style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  tx(en: 'Recording…', pt: 'Gravando…', es: 'Grabando…'),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
      IconButton(
        key: const ValueKey('server_record_send'),
        tooltip: tx(en: 'Send', pt: 'Enviar', es: 'Enviar'),
        onPressed: () => _finishRecording(node),
        icon: Icon(Icons.send, color: AppColors.neonCyan, size: 24),
      ),
    ];
  }

  Widget _dateDivider(DateTime date) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.dialogBackground,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Text(
            ChatTime.dateHeader(date),
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  Widget _mentionsPopup(ServerNode node, String query, MemberLook Function(String) lookOf) {
    final matches = node.members
        .where((m) {
          final name = lookOf(m.userId).name.toLowerCase();
          final nick = m.nickname.toLowerCase();
          final id = m.userId.toLowerCase();
          return name.contains(query) || nick.contains(query) || id.startsWith(query);
        })
        .take(5)
        .toList();
    if (matches.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Material(
        key: const ValueKey('server_mentions_popup'),
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        elevation: 6,
        clipBehavior: Clip.antiAlias,
        child: Container(
          constraints: const BoxConstraints(maxHeight: 180),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
          ),
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: matches.length,
            itemBuilder: (context, i) {
              final member = matches[i];
              final name = lookOf(member.userId).name;
              return ListTile(
                dense: true,
                leading: MemberAvatar(userId: member.userId, name: name, photo: lookOf(member.userId).photo, size: 24),
                title: Text(
                  name,
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: member.nickname.isNotEmpty ? Text(member.userId, style: TextStyle(color: AppColors.textMuted, fontSize: 11)) : null,
                onTap: () => _applyMention(member, query, name),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _actions(ServerNode node, ServerMessage message) async {
    final mine = message.author == node.myId;
    final canModerate = node.permissionsOf(node.myId) & Permission.deleteMessages != 0;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.dialogBackground,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final emoji in _quickReactions)
                    InkWell(
                      key: ValueKey('server_react_$emoji'),
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => Navigator.pop(sheetContext, 'react:$emoji'),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(emoji, style: const TextStyle(fontSize: 24)),
                      ),
                    ),
                  InkWell(
                    key: const ValueKey('server_react_more'),
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => Navigator.pop(sheetContext, 'react_more'),
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.add_reaction_outlined, size: 24, color: AppColors.neonCyan),
                    ),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: Text(tx(en: 'Reply', pt: 'Responder', es: 'Responder')),
              onTap: () => Navigator.pop(sheetContext, 'reply'),
            ),
            if (message.text?.isNotEmpty ?? false)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: Text(tx(en: 'Copy text', pt: 'Copiar texto', es: 'Copiar texto')),
                onTap: () => Navigator.pop(sheetContext, 'copy'),
              ),
            if (mine && message.content == null)
              ListTile(
                key: const ValueKey('server_message_edit'),
                leading: const Icon(Icons.edit_outlined),
                title: Text(tx(en: 'Edit', pt: 'Editar', es: 'Editar')),
                onTap: () => Navigator.pop(sheetContext, 'edit'),
              ),
            if (mine || canModerate)
              ListTile(
                key: const ValueKey('server_message_delete'),
                leading: const Icon(Icons.delete_outline, color: AppColors.neonRed),
                title: Text(
                  tx(en: 'Delete', pt: 'Apagar', es: 'Eliminar'),
                  style: const TextStyle(color: AppColors.neonRed),
                ),
                onTap: () => Navigator.pop(sheetContext, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'react_more') {
      await showFullEmojiPicker(
        context,
        (emoji) => unawaited(node.react(widget.channelId, message.id, emoji, on: !(message.reactions[emoji]?.contains(node.myId) ?? false))),
      );
    } else if (action.startsWith('react:')) {
      final emoji = action.substring(6);
      await node.react(widget.channelId, message.id, emoji, on: !(message.reactions[emoji]?.contains(node.myId) ?? false));
    } else if (action == 'reply') {
      setState(() {
        _replying = message;
        _editing = null;
      });
      _focus.requestFocus();
    } else if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: message.text ?? ''));
    } else if (action == 'edit') {
      setState(() {
        _editing = message;
        _replying = null;
        _input.text = message.text ?? '';
      });
      _focus.requestFocus();
    } else if (action == 'delete') {
      await node.delete(widget.channelId, message.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final node = ref.watch(serverNodeProvider(widget.serverId));
    if (node == null) return const SizedBox.shrink();
    final channel = node.state?.channel(widget.channelId);
    final messages = node.messages(widget.channelId);
    final byId = {for (final message in messages) message.id: message};
    if (node.unread(widget.channelId) > 0) scheduleMicrotask(() => node.markRead(widget.channelId));
    final aliases = ref.watch(memberAliasesProvider);
    final looks = <String, MemberLook>{};
    MemberLook lookOf(String userId) => looks[userId] ??= memberLook(node, userId, aliases);
    String nameOf(String userId) => lookOf(userId).name;
    final isDesktop = MediaQuery.sizeOf(context).width >= 700;
    final writable = node.synced && node.canWrite(widget.channelId);

    final content = Column(
      children: [
        if (widget.searching)
          _ChannelSearchBar(
            controller: _searchController,
            focusNode: _searchFocus,
            total: _hitIds.length,
            index: _hitIndex,
            onChanged: (q) => _onSearchChanged(messages, q),
            onNext: _nextHit,
            onPrevious: _prevHit,
            onClose: () {
              _searchController.clear();
              setState(() {
                _hitIds = const [];
                _hitIndex = 0;
              });
              widget.onCloseSearch?.call();
            },
          ),
        Expanded(
          child: messages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.tag, size: 48, color: AppColors.textMuted),
                        const SizedBox(height: 12),
                        Text(
                          tx(en: 'Welcome to #${channel?.name ?? ''}', pt: 'Boas-vindas a #${channel?.name ?? ''}', es: 'Bienvenido a #${channel?.name ?? ''}'),
                          style: TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tx(
                            en: 'Messages here are end-to-end encrypted and travel only between members.',
                            pt: 'As mensagens aqui são criptografadas de ponta a ponta e só passam entre os membros.',
                            es: 'Los mensajes aquí están cifrados de extremo a extremo y solo viajan entre miembros.',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  key: ValueKey('server_messages_${widget.channelId}'),
                  reverse: true,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[messages.length - 1 - index];
                    final previous = messages.length - 2 - index >= 0 ? messages[messages.length - 2 - index] : null;
                    final grouped =
                        previous != null && previous.author == message.author && message.at - previous.at < 5 * 60 * 1000 && message.post.replyTo.isEmpty;
                    final showDate =
                        previous == null ||
                        !ChatTime.sameDay(DateTime.fromMillisecondsSinceEpoch(previous.at), DateTime.fromMillisecondsSinceEpoch(message.at));
                    final isHighlighted = _hitIds.isNotEmpty && _hitIds[_hitIndex] == message.id;

                    final row = KeyedSubtree(
                      key: _messageKeys.putIfAbsent(message.id, GlobalKey.new),
                      child: _MessageRow(
                        key: ValueKey('server_message_${message.id}'),
                        message: message,
                        name: nameOf(message.author),
                        photo: lookOf(message.author).photo,
                        aliased: lookOf(message.author).aliased,
                        nameColor: memberColor(node, message.author),
                        grouped: grouped && !showDate,
                        serverId: widget.serverId,
                        holders: node.holdersFor(message.author),
                        reply: byId[message.post.replyTo],
                        replyName: byId[message.post.replyTo] == null ? '' : nameOf(byId[message.post.replyTo]!.author),
                        myId: node.myId,
                        searchQuery: _searchController.text.trim(),
                        highlighted: isHighlighted,
                        onActions: () => _actions(node, message),
                        onReply: message.deleted
                            ? null
                            : () {
                                setState(() {
                                  _replying = message;
                                  _editing = null;
                                });
                                _focus.requestFocus();
                              },
                        onReact: (emoji) => node.react(widget.channelId, message.id, emoji, on: !(message.reactions[emoji]?.contains(node.myId) ?? false)),
                        onVote: (choices) => node.vote(widget.channelId, message.id, choices),
                      ),
                    );

                    if (showDate) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [_dateDivider(DateTime.fromMillisecondsSinceEpoch(message.at)), row],
                      );
                    }
                    return row;
                  },
                ),
        ),
        if (_replying != null || _editing != null)
          Container(
            color: AppColors.sidePanel,
            padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
            child: Row(
              children: [
                Icon(_editing != null ? Icons.edit_outlined : Icons.reply_rounded, size: 16, color: AppColors.neonCyan),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _editing != null
                        ? tx(en: 'Editing message', pt: 'Editando mensagem', es: 'Editando mensaje')
                        : tx(
                            en: 'Replying to ${nameOf(_replying!.author)}',
                            pt: 'Respondendo a ${nameOf(_replying!.author)}',
                            es: 'Respondiendo a ${nameOf(_replying!.author)}',
                          ),
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () => setState(() {
                    if (_editing != null) _input.clear();
                    _replying = null;
                    _editing = null;
                  }),
                ),
              ],
            ),
          ),
        if (_emojis && !isDesktop)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: ExpressivePanel(
              height: 300,
              onEmoji: _insert,
              onBackspace: _backspace,
              onGif: (gif) => _sendGif(node, gif),
              onSticker: (sticker) => _sendSticker(node, sticker),
            ),
          ),
        if (_emojiCandidates.isNotEmpty) _emojiSuggestionsPopup(),
        if (_editing == null && _blocked(node) == null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ValueListenableBuilder(
              valueListenable: _input,
              builder: (context, value, _) => EmojiMixBar(
                text: value.text,
                onPick: (pick) {
                  _input.clear();
                  _sendSticker(node, pick);
                },
              ),
            ),
          ),
        if (_mentionQuery != null) _mentionsPopup(node, _mentionQuery!, lookOf),
        if (_blocked(node) case final reason?)
          SafeArea(
            top: false,
            child: Container(
              key: const ValueKey('server_composer_blocked'),
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.surfaceElevated, borderRadius: BorderRadius.circular(10)),
              child: Text(
                reason,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textMuted),
              ),
            ),
          )
        else
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
              child: Container(
                decoration: BoxDecoration(color: AppColors.surfaceElevated, borderRadius: BorderRadius.circular(10)),
                child: Row(
                  children: [
                    if (_isRecording)
                      ..._recordingRow(node)
                    else ...[
                      IconButton(
                        key: _attachButtonKey,
                        tooltip: tx(en: 'Attach', pt: 'Anexar', es: 'Adjuntar'),
                        icon: Icon(Icons.add_circle_outline_rounded, color: AppColors.textMuted),
                        onPressed: node.synced && !_sending ? () => _attach(node) : null,
                      ),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('server_composer'),
                          controller: _input,
                          focusNode: _focus,
                          minLines: 1,
                          maxLines: 6,
                          maxLength: ServerPost.maxText,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(node),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            counterText: '',
                            hintText: tx(
                              en: 'Message #${channel?.name ?? ''}',
                              pt: 'Mensagem em #${channel?.name ?? ''}',
                              es: 'Mensaje en #${channel?.name ?? ''}',
                            ),
                          ),
                        ),
                      ),
                      ExpressiveFlyout(
                        open: _emojis && isDesktop,
                        onDismiss: () => setState(() => _emojis = false),
                        onEmoji: _insert,
                        onBackspace: _backspace,
                        onGif: (gif) => _sendGif(node, gif),
                        onSticker: (sticker) => _sendSticker(node, sticker),
                        child: IconButton(
                          key: const ValueKey('server_emoji_button'),
                          tooltip: tx(en: 'Emojis', pt: 'Emojis', es: 'Emojis'),
                          icon: Icon(Icons.emoji_emotions_outlined, color: _emojis ? AppColors.neonCyan : AppColors.textMuted),
                          onPressed: () => setState(() => _emojis = !_emojis),
                        ),
                      ),
                      ListenableBuilder(
                        listenable: _input,
                        builder: (context, _) {
                          final hasText = _input.text.trim().isNotEmpty;
                          if (!hasText && !_sending) {
                            return IconButton(
                              key: const ValueKey('server_voice_record'),
                              tooltip: tx(en: 'Record voice message', pt: 'Gravar mensagem de voz', es: 'Grabar mensaje de voz'),
                              icon: Icon(Icons.mic, color: AppColors.textMuted),
                              onPressed: node.synced ? _startRecording : null,
                            );
                          }
                          return IconButton(
                            key: const ValueKey('server_send'),
                            tooltip: tx(en: 'Send', pt: 'Enviar', es: 'Enviar'),
                            icon: _sending
                                ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neonCyan))
                                : Icon(Icons.send_rounded, color: AppColors.neonCyan),
                            onPressed: node.synced ? () => _send(node) : null,
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    if (!writable) return content;
    return DesktopDropZone(
      onSend: (files, caption) => _sending ? Future.value() : sendFiles(node, files, caption: caption),
      child: content,
    );
  }
}

class _MessageRow extends StatefulWidget {
  const _MessageRow({
    super.key,
    required this.message,
    required this.name,
    required this.photo,
    required this.aliased,
    required this.nameColor,
    required this.grouped,
    required this.serverId,
    required this.holders,
    required this.reply,
    required this.replyName,
    required this.myId,
    required this.onActions,
    required this.onReply,
    required this.onReact,
    required this.onVote,
    this.searchQuery = '',
    this.highlighted = false,
  });

  final ServerMessage message;
  final String name;
  final Uint8List? photo;
  final bool aliased;
  final Color nameColor;
  final bool grouped;
  final String serverId;
  final List<String> holders;
  final ServerMessage? reply;
  final String replyName;
  final String myId;
  final VoidCallback onActions;
  final VoidCallback? onReply;
  final ValueChanged<String> onReact;
  final ValueChanged<List<int>> onVote;
  final String searchQuery;
  final bool highlighted;

  @override
  State<_MessageRow> createState() => _MessageRowState();
}

class _MessageRowState extends State<_MessageRow> {
  bool _hovered = false;

  Widget _hoverBtn(String emoji, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(emoji, style: const TextStyle(fontSize: 14)),
      ),
    );
  }

  Widget _buildBody(BuildContext context, String text, String searchQuery) {
    final links = findLinks(text);
    final isQueryActive = searchQuery.isNotEmpty;
    final mentionRegex = RegExp(r'@[\w\u00C0-\u017F]+');

    List<InlineSpan> buildSpansForSegment(String segment) {
      final spans = <InlineSpan>[];
      if (segment.isEmpty) return spans;

      if (isQueryActive && segment.toLowerCase().contains(searchQuery.toLowerCase())) {
        final qLower = searchQuery.toLowerCase();
        var pos = 0;
        while (pos < segment.length) {
          final matchIdx = segment.toLowerCase().indexOf(qLower, pos);
          if (matchIdx == -1) {
            spans.addAll(buildSpansForSegment(segment.substring(pos)));
            break;
          }
          if (matchIdx > pos) {
            spans.addAll(buildSpansForSegment(segment.substring(pos, matchIdx)));
          }
          spans.add(
            TextSpan(
              text: segment.substring(matchIdx, matchIdx + searchQuery.length),
              style: TextStyle(backgroundColor: Color(0x66F0B232), fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
          );
          pos = matchIdx + searchQuery.length;
        }
        return spans;
      }

      var mentionPos = 0;
      for (final m in mentionRegex.allMatches(segment)) {
        if (m.start > mentionPos) {
          spans.add(TextSpan(text: segment.substring(mentionPos, m.start)));
        }
        spans.add(
          TextSpan(
            text: segment.substring(m.start, m.end),
            style: TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.bold),
          ),
        );
        mentionPos = m.end;
      }
      if (mentionPos < segment.length) {
        spans.add(TextSpan(text: segment.substring(mentionPos)));
      }
      return spans;
    }

    final allSpans = <InlineSpan>[];
    if (links.isEmpty) {
      allSpans.addAll(buildSpansForSegment(text));
    } else {
      var cursor = 0;
      for (final link in links) {
        if (link.start > cursor) {
          allSpans.addAll(buildSpansForSegment(text.substring(cursor, link.start)));
        }
        allSpans.add(
          TextSpan(
            text: link.originalTextIn(text),
            style: TextStyle(color: AppColors.neonCyan, decoration: TextDecoration.underline),
            recognizer: TapGestureRecognizer()
              ..onTap = () {
                confirmAndOpenLink(context, link.uri);
              },
          ),
        );
        cursor = link.end;
      }
      if (cursor < text.length) {
        allSpans.addAll(buildSpansForSegment(text.substring(cursor)));
      }
    }

    if (widget.message.edited) {
      allSpans.add(
        TextSpan(
          text: ' ${tx(en: '(edited)', pt: '(editada)', es: '(editado)')}',
          style: TextStyle(color: AppColors.textMuted, fontSize: 11),
        ),
      );
    }

    return Text.rich(
      TextSpan(children: allSpans),
      style: const TextStyle(color: Color(0xFFDCDDDE), fontSize: 15, height: 1.35),
    );
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final body = message.deleted
        ? Text(
            tx(en: 'Message deleted', pt: 'Mensagem apagada', es: 'Mensaje eliminado'),
            style: TextStyle(color: AppColors.textMuted, fontStyle: FontStyle.italic),
          )
        : _buildBody(context, message.text ?? '', widget.searchQuery);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            decoration: BoxDecoration(
              color: widget.highlighted ? AppColors.neonCyan.withValues(alpha: 0.12) : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: InkWell(
              onLongPress: widget.onActions,
              onSecondaryTap: widget.onActions,
              child: SwipeToReply(
                onReply: widget.onReply,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, widget.grouped ? 1 : 10, 16, 1),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.reply != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 48, bottom: 2),
                          child: Row(
                            children: [
                              Icon(Icons.subdirectory_arrow_right_rounded, size: 14, color: AppColors.textMuted),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  '${widget.replyName}: ${widget.reply!.deleted
                                      ? tx(en: 'Message deleted', pt: 'Mensagem apagada', es: 'Mensaje eliminado')
                                      : (widget.reply!.text?.isNotEmpty ?? false)
                                      ? widget.reply!.text
                                      : widget.reply!.content?.preview ?? ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 40,
                            child: widget.grouped
                                ? null
                                : GestureDetector(
                                    key: ValueKey('message_avatar_${message.author}'),
                                    onTap: () => showMemberProfile(context, widget.serverId, message.author),
                                    child: MouseRegion(
                                      cursor: SystemMouseCursors.click,
                                      child: MemberAvatar(userId: message.author, name: widget.name, photo: widget.photo),
                                    ),
                                  ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!widget.grouped)
                                  Row(
                                    children: [
                                      Flexible(
                                        child: GestureDetector(
                                          onTap: () => showMemberProfile(context, widget.serverId, message.author),
                                          child: MouseRegion(
                                            cursor: SystemMouseCursors.click,
                                            child: Text(
                                              widget.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: widget.nameColor,
                                                fontWeight: FontWeight.w700,
                                                fontStyle: widget.aliased ? FontStyle.italic : FontStyle.normal,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(clockOf(message.at), style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                                    ],
                                  ),
                                if (message.deleted || (message.text?.isNotEmpty ?? false)) body,
                                if (message.activity case final activity?)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: ActivityConversation(
                                      conversation: ServerNode.activityConversation(widget.serverId, message.post.channel),
                                      child: ActivityCard(content: activity, host: message.author, mine: message.author == widget.myId, hostName: widget.name),
                                    ),
                                  )
                                else if (message.content case final content?)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: BlobHolders(
                                        ids: widget.holders,
                                        child: switch (content) {
                                          final StickerContent sticker => StickerMessage(content: sticker, attachment: message.attachment),
                                          final GifContent gif when message.attachment != null => GifMessage(content: gif, attachment: message.attachment!),
                                          _ => ContentView(
                                            messageId: message.id,
                                            content: content,
                                            mine: message.author == widget.myId,
                                            userId: widget.myId,
                                            senderId: message.author,
                                            onVote: widget.onVote,
                                          ),
                                        },
                                      ),
                                    ),
                                  )
                                else if (message.attachment case final attachment?)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: BlobHolders(
                                      ids: widget.holders,
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: AttachmentView(attachment: attachment, mine: message.author == widget.myId, manualDownload: true),
                                      ),
                                    ),
                                  ),
                                if (message.reactions.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Wrap(
                                      spacing: 4,
                                      runSpacing: 4,
                                      children: [
                                        for (final entry in message.reactions.entries)
                                          InkWell(
                                            borderRadius: BorderRadius.circular(10),
                                            onTap: () => widget.onReact(entry.key),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: entry.value.contains(widget.myId)
                                                    ? AppColors.neonCyan.withValues(alpha: 0.15)
                                                    : AppColors.surfaceElevated,
                                                borderRadius: BorderRadius.circular(10),
                                                border: Border.all(color: entry.value.contains(widget.myId) ? AppColors.neonCyan : Colors.transparent),
                                              ),
                                              child: Text('${entry.key} ${entry.value.length}', style: TextStyle(fontSize: 12, color: AppColors.textPrimary)),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_hovered && !message.deleted)
            Positioned(
              top: -6,
              right: 16,
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColors.border),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 6, offset: const Offset(0, 2))],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _hoverBtn('👍', () => widget.onReact('👍')),
                    _hoverBtn('❤️', () => widget.onReact('❤️')),
                    IconButton(
                      key: ValueKey('server_hover_react_more_${widget.message.id}'),
                      icon: Icon(Icons.add_reaction_outlined, size: 16, color: AppColors.textSecondary),
                      tooltip: tx(en: 'Add reaction', pt: 'Adicionar reação', es: 'Añadir reacción'),
                      onPressed: () => showFullEmojiPicker(context, widget.onReact),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      icon: Icon(Icons.reply_rounded, size: 16, color: AppColors.textSecondary),
                      tooltip: tx(en: 'Reply', pt: 'Responder', es: 'Responder'),
                      onPressed: widget.onReply,
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      icon: Icon(Icons.more_horiz, size: 16, color: AppColors.textSecondary),
                      tooltip: tx(en: 'More actions', pt: 'Mais ações', es: 'Más acciones'),
                      onPressed: widget.onActions,
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class ServerProfileBar extends ConsumerWidget {
  const ServerProfileBar({super.key, required this.serverId});

  final String serverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final node = ref.watch(serverNodeProvider(serverId));
    if (node == null) return const SizedBox.shrink();
    final look = memberLook(node, node.myId, const {});
    final connected = node.members.where((member) => member.online && member.userId != node.myId).length;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      key: const ValueKey('server_profile_bar'),
      constraints: const BoxConstraints(minHeight: 52),
      padding: EdgeInsets.fromLTRB(8, 6, 8, bottom > 0 ? bottom : 6),
      color: AppColors.serverBackground,
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: const ValueKey('server_my_profile'),
              borderRadius: BorderRadius.circular(6),
              onTap: () => showMemberProfile(context, serverId, node.myId),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: [
                    MemberAvatar(userId: node.myId, name: look.name, size: 32, photo: look.photo),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            look.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            connected == 0
                                ? tx(en: 'No connections', pt: 'Sem conexões', es: 'Sin conexiones')
                                : tx(en: '$connected connected', pt: '$connected conectados', es: '$connected conectados'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const DeviceButtons(),
        ],
      ),
    );
  }
}
