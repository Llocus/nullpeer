import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../providers/chat_providers.dart';
import '../providers/friends_providers.dart';
import '../services/share_received.dart';

class SharePicker extends ConsumerStatefulWidget {
  const SharePicker({super.key, required this.onPick});
  final void Function(String chatId) onPick;
  @override
  ConsumerState<SharePicker> createState() => _SharePickerState();
}

class _SharePickerState extends ConsumerState<SharePicker> {
  final _ctrl = TextEditingController();
  String _q = '';

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(() {
      _q = _ctrl.text.toLowerCase();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = PendingShare.instance.waiting.value;
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final chat = ref.watch(chatControllerProvider);
    final friends = ref.watch(friendsProvider).accepted;
    final q = _q.trim();
    bool matches(String value) => q.isEmpty || value.toLowerCase().contains(q);
    final visible = <_Target>[
      if (userId.isNotEmpty && matches(tx(en: 'Saved messages', pt: 'Mensagens salvas', es: 'Mensajes guardados')))
        _Target(userId, tx(en: 'Saved messages', pt: 'Mensagens salvas', es: 'Mensajes guardados'), saved: true),
      for (final group in chat.groups.values)
        if (chat.inGroup(group.id) && matches(group.name)) _Target(group.id, group.name, group: true),
      for (final friend in friends)
        if (matches(friend.handle) || matches(friend.uniqueName) || matches(friend.displayName)) _Target(friend.id, friend.displayName),
    ];

    return Dialog(
      backgroundColor: AppColors.dialogBackground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tx(en: 'Share to…', pt: 'Compartilhar para…', es: 'Compartir con…'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      PendingShare.instance.discard();
                      Navigator.of(context).pop();
                    },
                    child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _SharePreview(items: items),
              const SizedBox(height: 12),
              TextField(
                controller: _ctrl,
                autofocus: MediaQuery.sizeOf(context).width >= 700,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: tx(en: 'Search…', pt: 'Buscar…', es: 'Buscar…'),
                  prefixIcon: const Icon(Icons.search, color: AppColors.textSecondary),
                  filled: true,
                  fillColor: AppColors.searchField,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 8),
              visible.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        tx(en: 'No conversations', pt: 'Nenhuma conversa', es: 'Sin conversaciones'),
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    )
                  : Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: visible.length,
                        itemBuilder: (context, i) {
                          final target = visible[i];
                          return ListTile(
                            key: ValueKey('share_pick_${target.id}'),
                            leading: CircleAvatar(
                              radius: 18,
                              backgroundColor: target.saved ? AppColors.neonCyan.withValues(alpha: 0.2) : AppColors.forId(target.id),
                              child: target.saved
                                  ? const Icon(Icons.bookmark_rounded, size: 18, color: AppColors.neonCyan)
                                  : target.group
                                  ? const Icon(Icons.groups_rounded, size: 18, color: Colors.white)
                                  : Text(target.name.characters.first.toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 14)),
                            ),
                            title: Text(target.name, style: const TextStyle(fontSize: 14)),
                            onTap: () {
                              PendingShare.instance.pickChat(target.id);
                              widget.onPick(target.id);
                            },
                          );
                        },
                      ),
                    ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Target {
  const _Target(this.id, this.name, {this.saved = false, this.group = false});

  final String id;
  final String name;
  final bool saved;
  final bool group;
}

class _SharePreview extends StatelessWidget {
  const _SharePreview({required this.items});
  final List<SharedItem> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in items.take(3))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(item.isFile ? Icons.attach_file : Icons.text_fields, size: 16, color: AppColors.textSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.isFile ? item.name : (item.text ?? ''),
                      style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          if (items.length > 3)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                tx(en: '+${items.length - 3} more', pt: '+${items.length - 3} mais', es: '+${items.length - 3} más'),
                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
        ],
      ),
    );
  }
}
