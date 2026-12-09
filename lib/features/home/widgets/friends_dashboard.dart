import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../../core/ui/header_actions.dart';
import '../../chat/models/friend.dart';
import '../../chat/models/presence.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/providers/friends_providers.dart';
import '../../chat/widgets/contact_settings_dialogs.dart';

enum FriendsFilter { available, all, pending }

class FriendsFilterController extends Notifier<FriendsFilter> {
  @override
  FriendsFilter build() => FriendsFilter.available;

  void set(FriendsFilter filter) => state = filter;
}

final friendsFilterProvider = NotifierProvider<FriendsFilterController, FriendsFilter>(FriendsFilterController.new);

extension on FriendsFilter {
  String get label => switch (this) {
    FriendsFilter.available => tx(en: 'Available', pt: 'Disponível', es: 'Disponibles'),
    FriendsFilter.all => tx(en: 'All', pt: 'Todos', es: 'Todos'),
    FriendsFilter.pending => tx(en: 'Pending', pt: 'Pendente', es: 'Pendientes'),
  };
}

class FriendsDashboard extends ConsumerWidget {
  const FriendsDashboard({super.key, required this.onMessage});

  final ValueChanged<String> onMessage;

  static const desktopBreakpoint = 850.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktop = MediaQuery.sizeOf(context).width >= desktopBreakpoint;
    final filter = ref.watch(friendsFilterProvider);
    final friends = ref.watch(friendsProvider);
    final chat = ref.watch(chatControllerProvider);
    final pending = friends.pending;
    final shown = switch (filter) {
      FriendsFilter.pending => pending,
      FriendsFilter.available => friends.accepted.where((friend) => chat.presenceOf(friend.id).isReachable).toList(),
      FriendsFilter.all => friends.accepted,
    };
    void select(FriendsFilter value) => ref.read(friendsFilterProvider.notifier).set(value);
    final tabs = [
      _FilterTab(label: FriendsFilter.available.label, selected: filter == FriendsFilter.available, onTap: () => select(FriendsFilter.available)),
      _FilterTab(label: FriendsFilter.all.label, selected: filter == FriendsFilter.all, onTap: () => select(FriendsFilter.all)),
      _FilterTab(
        key: const ValueKey('friends_filter_pending'),
        label: FriendsFilter.pending.label,
        selected: filter == FriendsFilter.pending,
        badge: friends.incoming.length,
        onTap: () => select(FriendsFilter.pending),
      ),
    ];
    return Container(
      color: AppColors.mainBackground,
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: desktop ? 12 : 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: desktop
                ? Row(
                    children: [
                      const Icon(Icons.people_alt, color: AppColors.textMuted),
                      const SizedBox(width: 12),
                      Text(
                        tx(en: 'Friends', pt: 'Amigos', es: 'Amigos'),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      const SizedBox(width: 16),
                      Container(width: 1, height: 20, color: AppColors.border),
                      const SizedBox(width: 16),
                      ...tabs,
                      const Spacer(),
                      ElevatedButton(
                        key: const ValueKey('friends_add'),
                        onPressed: () => showAddFriendDialog(context),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.neonGreen,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        ),
                        child: Text(
                          tx(en: 'Add', pt: 'Adicionar', es: 'Agregar'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  )
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: tabs),
                  ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.all(desktop ? 24 : 12),
              child: friends.loading && friends.friends.isEmpty
                  ? const Center(child: CircularProgressIndicator(color: AppColors.neonCyan))
                  : shown.isEmpty
                  ? Center(
                      child: Text(
                        filter == FriendsFilter.pending
                            ? tx(en: 'No requests.', pt: 'Nenhuma solicitação.', es: 'No hay solicitudes.')
                            : tx(en: 'No friends found.', pt: 'Nenhum amigo encontrado.', es: 'No se encontraron amigos.'),
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${filter.label.toUpperCase()} — ${shown.length}',
                          style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.bold, fontSize: 11),
                        ),
                        const SizedBox(height: 16),
                        Expanded(
                          child: ListView.separated(
                            itemCount: shown.length,
                            separatorBuilder: (_, _) => const Divider(color: AppColors.border),
                            itemBuilder: (context, index) => _FriendRow(friend: shown[index], desktop: desktop, onMessage: onMessage),
                          ),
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

class _FriendRow extends ConsumerWidget {
  const _FriendRow({required this.friend, required this.desktop, required this.onMessage});

  final Friend friend;
  final bool desktop;
  final ValueChanged<String> onMessage;

  Future<void> _run(BuildContext context, Future<String?> action) async {
    final error = await action;
    if (error != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(txError(error))));
  }

  Future<void> _confirmRemove(BuildContext context, WidgetRef ref, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.mainBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.border),
        ),
        title: Text(
          tx(en: 'Remove friend', pt: 'Desfazer Amizade', es: 'Eliminar amistad'),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Text(
          tx(
            en: 'Are you sure you want to remove your friendship with $name?',
            pt: 'Tem certeza que deseja desfazer amizade com $name?',
            es: '¿Seguro que quieres eliminar la amistad con $name?',
          ),
          style: const TextStyle(color: AppColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
              style: const TextStyle(color: AppColors.textMuted),
            ),
          ),
          ElevatedButton(
            key: const ValueKey('friend_remove_confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.neonRed.withValues(alpha: 0.2), foregroundColor: AppColors.neonRed, elevation: 0),
            child: Text(
              tx(en: 'Remove', pt: 'Remover', es: 'Quitar'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) await _run(context, ref.read(friendsProvider.notifier).remove(friend.id));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contact = ref.watch(contactProvider(friend.id));
    final presence = contact?.presence ?? PresenceStatus.offline;
    final name = contact?.name ?? friend.displayName;
    final handle = friend.displayName;
    final note = contact?.note ?? '';
    final reason = friend.pending && friend.incoming && friend.note.isNotEmpty ? ref.watch(requestNoteProvider((friend.id, friend.note))).value : null;
    final controller = ref.read(friendsProvider.notifier);
    return InkWell(
      key: friend.accepted ? ValueKey('friend_${friend.id}') : ValueKey('request_${friend.id}'),
      onTap: friend.accepted ? () => onMessage(friend.id) : null,
      mouseCursor: SystemMouseCursors.click,
      child: ListTile(
        contentPadding: desktop ? null : const EdgeInsets.symmetric(horizontal: 4),
        leading: AppAvatar(
          photo: contact?.photo,
          name: name,
          radius: 20,
          presence: friend.accepted ? presence : null,
          statusBorderColor: AppColors.mainBackground,
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: nameStyle(contact, const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ),
            if (name != handle) ...[const SizedBox(width: 6), Text(handle, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12))],
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    friend.accepted ? presence.label : tx(en: 'Pending', pt: 'Pendente', es: 'Pendiente'),
                    style: TextStyle(
                      color: friend.accepted && presence.isReachable ? presence.color : AppColors.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (friend.accepted && note.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    const Text('•', style: TextStyle(color: AppColors.textSecondary, fontSize: 10)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontStyle: FontStyle.italic),
                      ),
                    ),
                  ],
                ],
              ),
              if (reason != null && reason.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  tx(en: 'Reason: $reason', pt: 'Motivo: $reason', es: 'Motivo: $reason'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12, fontStyle: FontStyle.italic),
                ),
              ],
            ],
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: friend.accepted
              ? [
                  CircleAction(
                    key: ValueKey('friend_message_${friend.id}'),
                    icon: Icons.chat_bubble,
                    label: tx(en: 'Send message', pt: 'Enviar mensagem', es: 'Enviar mensaje'),
                    onTap: () => onMessage(friend.id),
                  ),
                  const SizedBox(width: 8),
                  CircleAction(
                    key: ValueKey('friend_remove_${friend.id}'),
                    icon: Icons.person_remove,
                    label: tx(en: 'Remove friend', pt: 'Remover amigo', es: 'Eliminar amigo'),
                    onTap: () => _confirmRemove(context, ref, name),
                  ),
                ]
              : friend.incoming
              ? [
                  CircleAction(
                    key: ValueKey('friend_accept_${friend.id}'),
                    icon: Icons.check,
                    color: AppColors.neonGreen,
                    label: tx(en: 'Accept request', pt: 'Aceitar pedido', es: 'Aceptar solicitud'),
                    onTap: () => _run(context, controller.accept(friend.id)),
                  ),
                  const SizedBox(width: 8),
                  CircleAction(
                    key: ValueKey('friend_decline_${friend.id}'),
                    icon: Icons.close,
                    color: AppColors.neonRed,
                    label: tx(en: 'Decline request', pt: 'Recusar pedido', es: 'Rechazar solicitud'),
                    onTap: () => _run(context, controller.remove(friend.id)),
                  ),
                ]
              : [
                  CircleAction(
                    key: ValueKey('friend_cancel_${friend.id}'),
                    icon: Icons.close,
                    label: tx(en: 'Cancel request', pt: 'Cancelar pedido', es: 'Cancelar solicitud'),
                    onTap: () => _run(context, controller.remove(friend.id)),
                  ),
                ],
        ),
      ),
    );
  }
}

class _FilterTab extends StatelessWidget {
  const _FilterTab({super.key, required this.label, required this.selected, required this.onTap, this.badge = 0});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      mouseCursor: SystemMouseCursors.click,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.neonCyan.withValues(alpha: 0.12) : Colors.transparent,
          border: Border.all(color: selected ? AppColors.neonCyan.withValues(alpha: 0.5) : Colors.transparent),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                color: selected ? AppColors.neonCyan : AppColors.textMuted,
                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                fontSize: 13,
              ),
            ),
            if (badge > 0) ...[
              const SizedBox(width: 6),
              CircleAvatar(
                backgroundColor: AppColors.neonRed,
                radius: 8,
                child: Text(
                  '$badge',
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> showAddFriendDialog(BuildContext context) => showDialog<void>(context: context, builder: (_) => const _AddFriendDialog());

class _AddFriendDialog extends ConsumerStatefulWidget {
  const _AddFriendDialog();

  @override
  ConsumerState<_AddFriendDialog> createState() => _AddFriendDialogState();
}

class _AddFriendDialogState extends ConsumerState<_AddFriendDialog> {
  final _target = TextEditingController();
  final _note = TextEditingController();
  bool _sending = false;
  bool _withNote = false;
  String? _error;

  static const maxNoteLength = 280;

  @override
  void dispose() {
    _target.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_target.text.trim().isEmpty) return;
    setState(() => _sending = true);
    final note = _withNote ? _note.text.trim() : '';
    final chat = ref.read(chatControllerProvider.notifier);
    final result = await ref
        .read(friendsProvider.notifier)
        .request(_target.text, sealNote: note.isEmpty ? null : (userId) => chat.sealRequestNote(userId, note));
    if (!mounted) return;
    if (result.error != null) {
      setState(() {
        _sending = false;
        _error = txError(result.error!);
      });
      return;
    }
    ref.read(friendsFilterProvider.notifier).set(result.connected ? FriendsFilter.all : FriendsFilter.pending);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final fieldDecoration = InputDecoration(filled: true, fillColor: AppColors.serverBackground, border: const OutlineInputBorder());
    return AlertDialog(
      backgroundColor: AppColors.sidePanel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: AppColors.border),
      ),
      title: Text(
        tx(en: 'ADD FRIEND', pt: 'ADICIONAR AMIGO', es: 'AGREGAR AMIGO'),
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tx(
              en: 'Add using name#tag or the unique name.',
              pt: 'Adicione usando nome#tag ou o nome único.',
              es: 'Agrega usando nombre#etiqueta o el nombre único.',
            ),
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('add_friend_handle'),
            controller: _target,
            autofocus: true,
            onSubmitted: (_) => _send(),
            style: const TextStyle(color: Colors.white),
            decoration: fieldDecoration.copyWith(
              hintText: tx(en: 'E.g.: bob#1928 or bob', pt: 'Ex: bob#1928 ou bob', es: 'Ej: bob#1928 o bob'),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                key: const ValueKey('add_friend_error'),
                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
              ),
            ),
          if (_withNote) ...[
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('add_friend_note'),
              controller: _note,
              maxLength: maxNoteLength,
              style: const TextStyle(color: Colors.white),
              decoration: fieldDecoration.copyWith(
                labelText: tx(
                  en: 'Why are you adding them? (optional)',
                  pt: 'Por que você está adicionando? (opcional)',
                  es: '¿Por qué lo agregas? (opcional)',
                ),
                labelStyle: const TextStyle(color: AppColors.textMuted),
              ),
            ),
          ] else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('add_friend_note_open'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: AppColors.textSecondary,
                  textStyle: const TextStyle(fontSize: 12),
                ),
                onPressed: () => setState(() => _withNote = true),
                icon: const Icon(Icons.add, size: 14),
                label: Text(tx(en: 'Add a note', pt: 'Adicionar justificativa', es: 'Agregar una nota')),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
            style: const TextStyle(color: AppColors.textMuted),
          ),
        ),
        ElevatedButton(
          key: const ValueKey('add_friend_send'),
          onPressed: _sending ? null : _send,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: Colors.black),
          child: _sending
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tx(en: 'Send', pt: 'Enviar', es: 'Enviar')),
        ),
      ],
    );
  }
}
