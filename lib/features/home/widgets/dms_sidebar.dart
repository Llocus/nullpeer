import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../stories/widgets/story_ring.dart';
import '../../../core/ui/app_avatar.dart';
import '../../auth/providers/auth_providers.dart';
import '../../calls/widgets/device_bar.dart';
import '../../chat/models/chat_message.dart';
import '../../chat/models/contact.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/providers/friends_providers.dart';
import '../../chat/widgets/contact_settings_dialogs.dart';
import '../../saved_notes/saved_notes.dart';
import '../home_section.dart';
import '../../groups/models/group_state.dart';
import '../../groups/widgets/create_group_sheet.dart';
import '../../stories/widgets/story_bar.dart';

import 'profile_bar.dart';

class _Entry {
  const _Entry({this.contact, this.group, required this.last, required this.unread, required this.pinned, required this.archived});

  final Contact? contact;
  final GroupState? group;

  String get id => contact?.id ?? group!.id;

  String get name => contact?.name ?? group!.name;

  bool matches(String query) => contact?.matches(query) ?? group!.name.toLowerCase().contains(query.toLowerCase());

  final ChatMessage? last;
  final int unread;
  final bool pinned;
  final bool archived;
}

class _MessageHit {
  const _MessageHit({required this.chatId, required this.title, required this.message, required this.notes});

  final String chatId;
  final String title;
  final ChatMessage message;
  final bool notes;
}

class DmsSidebar extends ConsumerStatefulWidget {
  const DmsSidebar({
    super.key,
    required this.section,
    required this.selectedChatId,
    required this.onOpenChat,
    required this.onSection,
    this.onOpenServer,
    this.mobile = false,
  });

  final HomeSection section;
  final String? selectedChatId;
  final ValueChanged<String> onOpenChat;
  final ValueChanged<HomeSection> onSection;
  final ValueChanged<String>? onOpenServer;
  final bool mobile;

  @override
  ConsumerState<DmsSidebar> createState() => _DmsSidebarState();
}

class _DmsSidebarState extends ConsumerState<DmsSidebar> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final Set<String> _selected = {};
  String _query = '';
  bool _archivedView = false;
  bool _storiesOpen = false;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _clearSelection() {
    if (_selected.isNotEmpty) setState(_selected.clear);
  }

  void _toggle(String id) => setState(() => _selected.contains(id) ? _selected.remove(id) : _selected.add(id));

  List<_Entry> _entries() {
    final chat = ref.watch(chatControllerProvider);
    final entries = <_Entry>[];
    for (final contact in ref.watch(contactsProvider)) {
      final last = chat.lastMessage(contact.id);
      final unread = chat.unread[contact.id] ?? 0;
      if (last == null && unread == 0) continue;
      entries.add(_Entry(contact: contact, last: last, unread: unread, pinned: chat.pinned.contains(contact.id), archived: chat.archived.contains(contact.id)));
    }
    for (final group in chat.groups.values) {
      if (!chat.inGroup(group.id) && chat.messagesFor(group.id).isEmpty) continue;
      entries.add(
        _Entry(
          group: group,
          last: chat.lastMessage(group.id),
          unread: chat.unread[group.id] ?? 0,
          pinned: chat.pinned.contains(group.id),
          archived: chat.archived.contains(group.id),
        ),
      );
    }
    entries.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      if (a.pinned) return chat.pinned.indexOf(a.id).compareTo(chat.pinned.indexOf(b.id));
      int at(_Entry entry) => entry.last?.sentAt ?? chat.groupSince[entry.id] ?? 0;
      return at(b).compareTo(at(a));
    });
    return entries;
  }

  void _pin(Iterable<String> ids, bool pinned) {
    final accepted = ref.read(chatControllerProvider.notifier).setPinned(ids, pinned);
    if (!accepted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tx(en: 'You can pin up to 3 chats.', pt: 'Você pode fixar no máximo 3 conversas.', es: 'Puedes fijar como máximo 3 chats.')),
        ),
      );
    }
  }

  Future<void> _delete(Iterable<String> ids) async {
    final list = ids.toList();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        title: Text(
          tx(en: 'Delete chats?', pt: 'Excluir conversas?', es: '¿Eliminar chats?'),
          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
        ),
        content: Text(
          tx(
            en: 'The history of ${list.length} chat(s) will be deleted from this device.',
            pt: 'O histórico de ${list.length} conversa(s) será apagado deste dispositivo.',
            es: 'El historial de ${list.length} chat(s) se borrará de este dispositivo.',
          ),
          style: TextStyle(color: AppColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          ElevatedButton(
            key: const ValueKey('chats_delete_confirm'),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.neonRed, foregroundColor: AppColors.textPrimary),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tx(en: 'Delete', pt: 'Excluir', es: 'Eliminar')),
          ),
        ],
      ),
    );
    if (confirmed == true) ref.read(chatControllerProvider.notifier).deleteConversations(list);
  }

  Future<void> _contextMenu(Offset position, _Entry entry) async {
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<String>(
      context: context,
      color: AppColors.surfaceElevated,
      position: RelativeRect.fromRect(position & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        if (!entry.archived)
          _menuItem(
            'pin',
            entry.pinned ? Icons.push_pin_outlined : Icons.push_pin,
            entry.pinned ? tx(en: 'Unpin', pt: 'Desafixar', es: 'Desfijar') : tx(en: 'Pin', pt: 'Fixar', es: 'Fijar'),
          ),
        _menuItem(
          'archive',
          entry.archived ? Icons.unarchive_outlined : Icons.archive_outlined,
          entry.archived
              ? tx(en: 'Unarchive chat', pt: 'Desarquivar conversa', es: 'Desarchivar chat')
              : tx(en: 'Archive chat', pt: 'Arquivar conversa', es: 'Archivar chat'),
        ),
        _menuItem('select', Icons.check_circle_outline, tx(en: 'Select', pt: 'Selecionar', es: 'Seleccionar')),
        _menuItem(
          'delete',
          Icons.delete_outline,
          tx(en: 'Delete', pt: 'Excluir', es: 'Eliminar'),
          color: AppColors.neonRed,
        ),
      ],
    );
    final id = entry.id;
    switch (action) {
      case 'pin':
        _pin([id], !entry.pinned);
      case 'archive':
        ref.read(chatControllerProvider.notifier).setArchived([id], !entry.archived);
      case 'select':
        _toggle(id);
      case 'delete':
        await _delete([id]);
    }
  }

  PopupMenuItem<String> _menuItem(String value, IconData icon, String label, {Color? color}) => PopupMenuItem(
    value: value,
    child: Row(
      children: [
        Icon(icon, size: 18, color: color ?? AppColors.menuText),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(color: color ?? AppColors.menuText, fontSize: 14)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final entries = _entries();
    final active = entries.where((entry) => !entry.archived).toList();
    final archived = entries.where((entry) => entry.archived).toList();
    final selecting = _selected.isNotEmpty;
    final pendingRequests = ref.watch(friendsProvider.select((state) => state.incoming.length));
    final loading = ref.watch(friendsProvider.select((state) => state.loading && state.friends.isEmpty));
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.sidePanel,
          border: widget.mobile ? null : Border(right: BorderSide(color: AppColors.border, width: 0.5)),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _searchField(),
              if (!widget.mobile && _query.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Column(
                    children: [
                      _navItem(
                        Icons.people_alt,
                        tx(en: 'Friends', pt: 'Amigos', es: 'Amigos'),
                        HomeSection.friends,
                        badge: pendingRequests,
                      ),
                      const SizedBox(height: 2),
                      _navItem(Icons.grid_view_rounded, tx(en: 'Menu', pt: 'Menu', es: 'Menú'), HomeSection.menu),
                      const SizedBox(height: 2),
                      _navItem(Icons.settings, tx(en: 'Settings', pt: 'Configurações', es: 'Configuración'), HomeSection.settings),
                    ],
                  ),
                ),
              if (_query.isEmpty && !_archivedView) ...[
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), child: _savedNotesTile()),
                if (archived.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), child: _archivedTile(archived)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  child: StatusTile(expanded: _storiesOpen, onToggle: selecting ? null : () => setState(() => _storiesOpen = !_storiesOpen)),
                ),
                if (_storiesOpen) const StoryBar(),
              ],
              if (selecting)
                _selectionBar(entries)
              else if (_archivedView)
                _archivedHeader(archived.length)
              else if (_query.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 16, right: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tx(en: 'DIRECT CHATS', pt: 'CONVERSAS DIRETAS', es: 'CHATS DIRECTOS'),
                          style: TextStyle(color: AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('sidebar_new_group'),
                        tooltip: tx(en: 'New group', pt: 'Novo grupo', es: 'Nuevo grupo'),
                        icon: Icon(Icons.group_add_outlined, size: 18, color: AppColors.textMuted),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => showCreateGroupSheet(context, onOpen: widget.onOpenChat),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: loading
                    ? Center(child: CircularProgressIndicator(color: AppColors.neonCyan))
                    : _query.isNotEmpty
                    ? _searchResults(entries)
                    : _archivedView
                    ? (archived.isEmpty ? _emptyArchived() : _list(archived))
                    : (active.isEmpty ? _emptyChats() : _list(active)),
              ),
              if (!widget.mobile) ...[ConnectedStrip(onOpenChat: widget.onOpenChat, onOpenServer: widget.onOpenServer), const ProfileBar()],
            ],
          ),
        ),
      ),
    );
  }

  Widget _searchField() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border, width: 0.5)),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.searchField,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: _searchFocus.hasFocus ? AppColors.neonCyan.withValues(alpha: 0.6) : Colors.transparent),
        ),
        child: Row(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Icon(Icons.search, color: AppColors.textSecondary, size: 16),
            ),
            Expanded(
              child: TextField(
                key: const ValueKey('dms_search'),
                controller: _search,
                focusNode: _searchFocus,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                cursorColor: AppColors.neonCyan,
                decoration: InputDecoration(
                  hintText: tx(
                    en: 'Search chats, friends or messages...',
                    pt: 'Buscar conversas, amigos ou mensagens...',
                    es: 'Buscar chats, amigos o mensajes...',
                  ),
                  hintStyle: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                ),
                onChanged: (value) => setState(() => _query = value.trim()),
              ),
            ),
            if (_search.text.isNotEmpty)
              InkWell(
                onTap: () {
                  _search.clear();
                  setState(() => _query = '');
                },
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.close, color: AppColors.textMuted, size: 16),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _navItem(IconData icon, String label, HomeSection section, {int badge = 0}) {
    final selected = widget.section == section;
    return InkWell(
      key: ValueKey('nav_${section.name}'),
      onTap: () {
        _clearSelection();
        widget.onSection(section);
      },
      mouseCursor: SystemMouseCursors.click,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: selected ? AppColors.bubbleFriend : Colors.transparent, borderRadius: BorderRadius.circular(4)),
        child: Row(
          children: [
            Icon(icon, color: selected ? AppColors.textPrimary : AppColors.textMuted, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? AppColors.textPrimary : AppColors.textMuted,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
            if (badge > 0) _badge(badge),
          ],
        ),
      ),
    );
  }

  static Widget _badge(int count) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(color: AppColors.neonRed, borderRadius: BorderRadius.circular(10)),
    child: Text(
      '$count',
      style: TextStyle(color: AppColors.textPrimary, fontSize: 10, fontWeight: FontWeight.bold),
    ),
  );

  Widget _savedNotesTile() {
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
    final selected = widget.section == HomeSection.conversations && widget.selectedChatId != null && widget.selectedChatId == userId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? AppColors.bubbleFriend : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: selected ? AppColors.neonCyan.withValues(alpha: 0.35) : Colors.transparent),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const ValueKey('dm_saved_notes'),
          dense: true,
          onTap: () {
            if (_selected.isNotEmpty || userId == null) return;
            widget.onOpenChat(userId);
          },
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.neonCyan.withValues(alpha: selected ? 0.25 : 0.12),
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.neonCyan.withValues(alpha: 0.6), width: 1.5),
            ),
            child: Icon(Icons.bookmark_rounded, color: AppColors.neonCyan, size: 20),
          ),
          title: Text(
            tx(en: 'Saved messages', pt: 'Mensagens Salvas', es: 'Mensajes guardados'),
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            tx(en: 'My notes • End-to-end encrypted', pt: 'Minhas notas • Criptografia de ponta a ponta', es: 'Mis notas • Cifrado de extremo a extremo'),
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
          ),
        ),
      ),
    );
  }

  Widget _archivedTile(List<_Entry> archived) {
    final unread = archived.fold(0, (sum, entry) => sum + entry.unread);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const ValueKey('dm_archived'),
          dense: true,
          onTap: () {
            _clearSelection();
            setState(() => _archivedView = true);
          },
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.border),
            ),
            child: Icon(Icons.archive_outlined, color: AppColors.textMuted, size: 18),
          ),
          title: Text(
            tx(en: 'Archived', pt: 'Arquivadas', es: 'Archivadas'),
            style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
          ),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: unread > 0 ? AppColors.neonCyan.withValues(alpha: 0.15) : AppColors.mainBackground,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: unread > 0 ? AppColors.neonCyan.withValues(alpha: 0.5) : AppColors.border, width: 0.8),
            ),
            child: Text(
              unread > 0 ? '$unread' : '${archived.length}',
              style: TextStyle(color: unread > 0 ? AppColors.neonCyan : AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ),
    );
  }

  Widget _selectionBar(List<_Entry> entries) {
    final selectedEntries = entries.where((entry) => _selected.contains(entry.id));
    final allPinned = selectedEntries.isNotEmpty && selectedEntries.every((entry) => entry.pinned);
    Widget action(IconData icon, Color color, String tooltip, VoidCallback onTap, {Key? key}) => Padding(
      padding: const EdgeInsets.only(left: 12),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          key: key,
          onTap: onTap,
          child: Icon(icon, color: color, size: 18),
        ),
      ),
    );
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: AppColors.neonRed.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(6)),
      child: Row(
        children: [
          Text(
            tx(en: '${_selected.length} selected', pt: '${_selected.length} selecionada(s)', es: '${_selected.length} seleccionada(s)'),
            style: const TextStyle(color: AppColors.neonRed, fontSize: 12, fontWeight: FontWeight.bold),
          ),
          const Spacer(),
          if (!_archivedView)
            action(
              allPinned ? Icons.push_pin : Icons.push_pin_outlined,
              AppColors.neonCyan,
              allPinned
                  ? tx(en: 'Unpin selected', pt: 'Desafixar selecionada(s)', es: 'Desfijar seleccionadas')
                  : tx(en: 'Pin selected', pt: 'Fixar selecionada(s)', es: 'Fijar seleccionadas'),
              () {
                _pin(_selected.toList(), !allPinned);
                _clearSelection();
              },
              key: const ValueKey('selection_pin'),
            ),
          action(
            _archivedView ? Icons.unarchive_outlined : Icons.archive_outlined,
            AppColors.neonCyan,
            _archivedView
                ? tx(en: 'Unarchive selected', pt: 'Desarquivar selecionada(s)', es: 'Desarchivar seleccionadas')
                : tx(en: 'Archive selected', pt: 'Arquivar selecionada(s)', es: 'Archivar seleccionadas'),
            () {
              ref.read(chatControllerProvider.notifier).setArchived(_selected.toList(), !_archivedView);
              _clearSelection();
            },
            key: const ValueKey('selection_archive'),
          ),
          action(Icons.delete, AppColors.neonRed, tx(en: 'Delete selected', pt: 'Excluir selecionada(s)', es: 'Eliminar seleccionadas'), () async {
            final ids = _selected.toList();
            _clearSelection();
            await _delete(ids);
          }),
          action(Icons.close, AppColors.textMuted, tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'), _clearSelection),
        ],
      ),
    );
  }

  Widget _archivedHeader(int count) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        children: [
          InkWell(
            key: const ValueKey('archived_back'),
            onTap: () {
              _clearSelection();
              setState(() => _archivedView = false);
            },
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.arrow_back, color: AppColors.textPrimary, size: 18),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            tx(en: 'ARCHIVED CHATS', pt: 'CONVERSAS ARQUIVADAS', es: 'CHATS ARCHIVADOS'),
            style: TextStyle(color: AppColors.textPrimary, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          const Spacer(),
          Text(
            '$count',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _empty(IconData icon, String title, {String? body, Widget? action}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppColors.textSecondary, size: 44),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.ink(0.7), fontSize: 14, fontWeight: FontWeight.bold),
            ),
            if (body != null) ...[
              const SizedBox(height: 6),
              Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 10), action],
          ],
        ),
      ),
    );
  }

  Widget _emptyChats() => _empty(
    Icons.chat_bubble_outline,
    tx(en: 'No recent chats', pt: 'Nenhuma conversa recente', es: 'No hay chats recientes'),
    body: tx(
      en: 'Start a chat with a friend and your conversations will show up here.',
      pt: 'Inicie um bate-papo com um amigo para que suas conversas apareçam aqui.',
      es: 'Inicia un chat con un amigo y tus conversaciones aparecerán aquí.',
    ),
  );

  Widget _emptyArchived() => _empty(
    Icons.inventory_2_outlined,
    tx(en: 'No archived chats', pt: 'Nenhuma conversa arquivada', es: 'No hay chats archivados'),
    action: TextButton.icon(
      onPressed: () => setState(() => _archivedView = false),
      icon: Icon(Icons.arrow_back, size: 14, color: AppColors.neonCyan),
      label: Text(
        tx(en: 'Back to chats', pt: 'Voltar às conversas', es: 'Volver a los chats'),
        style: TextStyle(color: AppColors.neonCyan, fontSize: 12),
      ),
    ),
  );

  Widget _list(List<_Entry> entries) => ListView.builder(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    itemCount: entries.length,
    itemBuilder: (context, index) => _chatRow(entries[index]),
  );

  String _groupLine(GroupState group) {
    final userId = ref.read(authControllerProvider).session?.userId ?? '';
    if (group.ended) return tx(en: 'This group has ended', pt: 'Este grupo foi encerrado', es: 'Este grupo terminó');
    if (!group.isMember(userId)) {
      return tx(en: 'You are no longer in this group', pt: 'Você não faz mais parte deste grupo', es: 'Ya no formas parte de este grupo');
    }
    final count = group.members.length;
    return count == 1 ? tx(en: '1 member', pt: '1 membro', es: '1 miembro') : tx(en: '$count members', pt: '$count membros', es: '$count miembros');
  }

  Widget _chatRow(_Entry entry) {
    final contact = entry.contact;
    final group = entry.group;
    final id = entry.id;
    final selecting = _selected.isNotEmpty;
    final checked = _selected.contains(id);
    final open = widget.section == HomeSection.conversations && widget.selectedChatId == id;
    final draft = ref.watch(draftsProvider.select((drafts) => drafts[id]));
    final hasDraft = (draft ?? '').trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: checked
            ? AppColors.neonCyan.withValues(alpha: 0.15)
            : open
            ? AppColors.bubbleFriend
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: checked ? BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.5)) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: GestureDetector(
          onSecondaryTapDown: (details) => _contextMenu(details.globalPosition, entry),
          child: ListTile(
            key: ValueKey('dm_$id'),
            onLongPress: () => _toggle(id),
            onTap: () => selecting ? _toggle(id) : widget.onOpenChat(id),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: StoryRing(
              userId: selecting ? null : contact?.id,
              child: AppAvatar(
                photo: contact?.photo ?? group?.photoBytes,
                name: entry.name,
                presence: selecting ? null : contact?.presence,
                statusBorderColor: open ? AppColors.bubbleFriend : AppColors.sidePanel,
                badge: selecting
                    ? Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: checked ? AppColors.neonCyan : Colors.transparent,
                          shape: BoxShape.circle,
                          border: Border.all(color: checked ? AppColors.neonCyan : AppColors.textMuted, width: 2),
                        ),
                        child: checked ? Icon(Icons.check, size: 10, color: AppColors.textPrimary) : null,
                      )
                    : null,
              ),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    entry.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: open ? AppColors.textPrimary : AppColors.textMuted,
                      fontSize: 14,
                      fontStyle: contact?.nicknamed ?? false ? FontStyle.italic : null,
                      fontWeight: entry.unread > 0 ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                ),
                if (entry.pinned)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(Icons.push_pin, key: ValueKey('pinned_$id'), size: 13, color: AppColors.textMuted),
                  ),
                if (entry.unread > 0 && !open) Padding(padding: const EdgeInsets.only(left: 6), child: _badge(entry.unread)),
              ],
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (group != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      _groupLine(group),
                      key: ValueKey('group_line_$id'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                    ),
                  ),
                if (contact != null && contact.note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      contact.note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontStyle: FontStyle.italic),
                    ),
                  ),
                if (hasDraft)
                  Text.rich(
                    key: ValueKey('draft_$id'),
                    TextSpan(
                      children: [
                        TextSpan(
                          text: tx(en: 'Draft: ', pt: 'Rascunho: ', es: 'Borrador: '),
                          style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600),
                        ),
                        TextSpan(text: draft!.replaceAll('\n', ' ')),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, int count, IconData icon, Color color) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
    child: Row(
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Text(
          '$title — $count',
          style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.5),
        ),
      ],
    ),
  );

  Widget _searchResults(List<_Entry> entries) {
    final query = _query.toLowerCase();
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final notesTitle = tx(en: 'Saved messages', pt: 'Mensagens Salvas', es: 'Mensajes guardados');
    final notesMatch = [
      notesTitle,
      tx(en: 'my notes', pt: 'minhas notas', es: 'mis notas'),
      'notes',
      'notas',
    ].any((word) => word.toLowerCase().contains(query));
    final chats = entries.where((entry) => entry.matches(query)).toList();
    final chatIds = chats.map((entry) => entry.id).toSet();
    final friends = ref.watch(contactsProvider).where((contact) => !chatIds.contains(contact.id) && contact.matches(query)).toList();
    final conversations = ref.watch(chatControllerProvider.select((chat) => chat.conversations));
    final titles = {
      for (final contact in ref.watch(contactsProvider)) contact.id: contact.name,
      for (final group in ref.watch(chatControllerProvider.select((chat) => chat.groups)).values) group.id: group.name,
    };
    final hits = <_MessageHit>[
      for (final entry in conversations.entries)
        if (titles[entry.key] case final title?)
          for (final message in entry.value.reversed)
            if (message.text.toLowerCase().contains(query)) _MessageHit(chatId: entry.key, title: title, message: message, notes: false),
      for (final note in ref.watch(savedNotesProvider.select((state) => state.notes)))
        if (note.text.toLowerCase().contains(query)) _MessageHit(chatId: userId, title: notesTitle, message: note, notes: true),
    ].take(50).toList();
    if (!notesMatch && chats.isEmpty && friends.isEmpty && hits.isEmpty) {
      return _empty(
        Icons.search_off_rounded,
        tx(en: "No results for '$_query'", pt: "Nenhum resultado para '$_query'", es: "Sin resultados para '$_query'"),
        body: tx(
          en: 'Check the name, handle, status or message text you typed.',
          pt: 'Verifique se digitou corretamente o nome, handle, recado ou trecho de mensagem.',
          es: 'Revisa el nombre, handle, estado o texto del mensaje que escribiste.',
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      children: [
        if (notesMatch) ...[
          _sectionHeader(tx(en: 'PERSONAL NOTES', pt: 'NOTAS PESSOAIS', es: 'NOTAS PERSONALES'), 1, Icons.bookmark_rounded, AppColors.neonCyan),
          _savedNotesTile(),
          const SizedBox(height: 8),
        ],
        if (chats.isNotEmpty) ...[
          _sectionHeader(tx(en: 'CHATS', pt: 'CONVERSAS', es: 'CHATS'), chats.length, Icons.chat_bubble_outline, AppColors.neonCyan),
          for (final entry in chats) _chatRow(entry),
          const SizedBox(height: 8),
        ],
        if (friends.isNotEmpty) ...[
          _sectionHeader(tx(en: 'FRIENDS', pt: 'AMIGOS', es: 'AMIGOS'), friends.length, Icons.people_alt_outlined, AppColors.neonGreen),
          for (final contact in friends) _friendResult(contact),
          const SizedBox(height: 8),
        ],
        if (hits.isNotEmpty) ...[
          _sectionHeader(
            tx(en: 'MESSAGE CONTENT', pt: 'CONTEÚDO DE MENSAGENS', es: 'CONTENIDO DE MENSAJES'),
            hits.length,
            Icons.message_outlined,
            AppColors.cyanSecondary,
          ),
          for (final hit in hits) _messageResult(hit),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _friendResult(Contact contact) {
    final handle = contact.friend.displayName;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () => widget.onOpenChat(contact.id),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: StoryRing(
            userId: contact.id,
            child: AppAvatar(photo: contact.photo, name: contact.name, presence: contact.presence),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  contact.name,
                  overflow: TextOverflow.ellipsis,
                  style: nameStyle(contact, TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600)),
                ),
              ),
              if (contact.name != handle) Text(handle, style: TextStyle(color: AppColors.textSecondary, fontSize: 11)),
            ],
          ),
          subtitle: contact.note.isNotEmpty
              ? Text(
                  contact.note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontStyle: FontStyle.italic),
                )
              : Text(contact.presence.label, style: TextStyle(color: contact.online ? contact.presence.color : AppColors.textSecondary, fontSize: 11)),
        ),
      ),
    );
  }

  Widget _messageResult(_MessageHit hit) {
    final date = hit.message.date;
    final time =
        '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    final color = hit.notes ? AppColors.neonCyan : AppColors.cyanSecondary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: AppColors.surfaceElevated.withValues(alpha: 0.5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: AppColors.border.withValues(alpha: 0.5), width: 0.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () => widget.onOpenChat(hit.chatId),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          leading: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.2), shape: BoxShape.circle),
            child: Icon(hit.notes ? Icons.bookmark_rounded : Icons.chat_bubble_outline, color: color, size: 16),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  hit.title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ),
              Text(time, style: TextStyle(color: AppColors.textSecondary, fontSize: 10)),
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              hit.message.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ),
        ),
      ),
    );
  }
}
