import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../../core/ui/header_actions.dart';
import '../../chat/providers/chat_providers.dart';
import '../../groups/widgets/create_group_sheet.dart';
import 'friends_dashboard.dart';

Future<void> showStartChatSheet(BuildContext context, {required ValueChanged<String> onOpen}) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: AppColors.surfaceElevated,
  isScrollControlled: true,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
  builder: (_) => _StartChatSheet(onOpen: onOpen),
);

class _StartChatSheet extends ConsumerStatefulWidget {
  const _StartChatSheet({required this.onOpen});

  final ValueChanged<String> onOpen;

  @override
  ConsumerState<_StartChatSheet> createState() => _StartChatSheetState();
}

class _StartChatSheetState extends ConsumerState<_StartChatSheet> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _addFriend() {
    Navigator.pop(context);
    showAddFriendDialog(context);
  }

  void _newGroup() {
    final navigator = Navigator.of(context);
    final parent = navigator.context;
    navigator.pop();
    showCreateGroupSheet(parent, onOpen: widget.onOpen);
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider);
    final filtered = contacts.where((contact) => contact.matches(_query)).toList();
    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scroll) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: SheetHandle()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  Text(
                    tx(en: 'New chat', pt: 'Nova Conversa', es: 'Nuevo chat'),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.person_add_alt_1, color: AppColors.neonCyan),
                    tooltip: tx(en: 'Add friend', pt: 'Adicionar Amigo', es: 'Agregar amigo'),
                    onPressed: _addFriend,
                  ),
                ],
              ),
            ),
            if (contacts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: SearchBox(
                  controller: _search,
                  hint: tx(en: 'Search friends by name or status...', pt: 'Buscar amigos pelo nome ou recado...', es: 'Buscar amigos por nombre o estado...'),
                  onChanged: (value) => setState(() => _query = value.trim()),
                ),
              ),
            const Divider(color: AppColors.border, height: 1),
            Expanded(
              child: contacts.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.people_outline, size: 48, color: Colors.white38),
                          const SizedBox(height: 12),
                          Text(
                            tx(en: 'No friends added yet', pt: 'Nenhum amigo adicionado ainda', es: 'Aún no has agregado amigos'),
                            style: const TextStyle(color: Colors.white70, fontSize: 14),
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: AppColors.neonCyan.withValues(alpha: 0.2), foregroundColor: AppColors.neonCyan),
                            icon: const Icon(Icons.person_add, size: 18),
                            label: Text(tx(en: 'Add friend', pt: 'Adicionar Amigo', es: 'Agregar amigo')),
                            onPressed: _addFriend,
                          ),
                        ],
                      ),
                    )
                  : filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.search_off, size: 44, color: AppColors.textSecondary),
                            const SizedBox(height: 10),
                            Text(
                              tx(
                                en: 'No friends found for "$_query"',
                                pt: 'Nenhum amigo encontrado para "$_query"',
                                es: 'No se encontraron amigos para "$_query"',
                              ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppColors.textMuted, fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: scroll,
                      itemCount: filtered.length + 1,
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return ListTile(
                            key: const ValueKey('start_group'),
                            leading: const CircleAvatar(
                              radius: 20,
                              backgroundColor: AppColors.bubbleFriend,
                              child: Icon(Icons.group_add, color: AppColors.neonCyan),
                            ),
                            title: Text(
                              tx(en: 'New group', pt: 'Novo grupo', es: 'Nuevo grupo'),
                              style: const TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.w600, fontSize: 15),
                            ),
                            onTap: _newGroup,
                          );
                        }
                        final contact = filtered[index - 1];
                        return ListTile(
                          key: ValueKey('start_chat_${contact.id}'),
                          leading: AppAvatar(
                            photo: contact.photo,
                            name: contact.name,
                            radius: 20,
                            presence: contact.presence,
                            statusBorderColor: AppColors.surfaceElevated,
                          ),
                          title: Text(
                            contact.name,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15),
                          ),
                          subtitle: contact.note.isNotEmpty
                              ? Text(
                                  contact.note,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontStyle: FontStyle.italic),
                                )
                              : Text(
                                  contact.presence.label,
                                  style: TextStyle(color: contact.online ? contact.presence.color : AppColors.textSecondary, fontSize: 12),
                                ),
                          onTap: () {
                            Navigator.pop(context);
                            widget.onOpen(contact.id);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
