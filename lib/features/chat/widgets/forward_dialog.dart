import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_client.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../auth/providers/auth_providers.dart';
import '../../saved_notes/saved_notes.dart';
import '../models/chat_message.dart';
import '../providers/chat_providers.dart';

Future<void> showForwardDialog(BuildContext context, List<ChatMessage> messages) => showDialog<void>(
  context: context,
  builder: (_) => _ForwardDialog(messages: messages),
);

class _ForwardDialog extends ConsumerStatefulWidget {
  const _ForwardDialog({required this.messages});

  final List<ChatMessage> messages;

  @override
  ConsumerState<_ForwardDialog> createState() => _ForwardDialogState();
}

class _ForwardDialogState extends ConsumerState<_ForwardDialog> {
  final _note = TextEditingController();
  final Set<String> _selected = {};
  String _query = '';
  bool _sending = false;

  static const _notesTarget = '#saved-notes';

  bool get _textOnly => widget.messages.every((message) => message.attachment == null);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final note = _note.text.trim();
    final chat = ref.read(chatControllerProvider.notifier);
    final peers = _selected.where((id) => id != _notesTarget).toList();
    try {
      await chat.forward(widget.messages, peers);
      if (note.isNotEmpty) {
        for (final peer in peers) {
          await chat.send(peer, note);
        }
      }
      if (_selected.contains(_notesTarget)) {
        final notes = ref.read(savedNotesProvider.notifier);
        for (final message in widget.messages) {
          if (message.text.isNotEmpty) await notes.add(message.text);
        }
        if (note.isNotEmpty) await notes.add(note);
      }
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(tx(en: 'Forwarded', pt: 'Encaminhada', es: 'Reenviado')),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) setState(() => _sending = false);
      messenger.showSnackBar(SnackBar(content: Text(txError(error.errorCode))));
    }
  }

  Widget _checkbox(bool value, VoidCallback onTap) => Checkbox(
    value: value,
    activeColor: AppColors.neonCyan,
    checkColor: Colors.black,
    side: BorderSide(color: AppColors.ink(0.38), width: 2),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    onChanged: (_) => onTap(),
  );

  void _toggle(String id) => setState(() => _selected.contains(id) ? _selected.remove(id) : _selected.add(id));

  Widget _preview() {
    final first = widget.messages.first;
    final icon = switch (first.attachment) {
      null => Icons.chat_bubble_outline,
      final attachment when attachment.isImage => Icons.image_outlined,
      final attachment when attachment.isAudio => Icons.headphones_outlined,
      _ => Icons.attach_file,
    };
    final label = widget.messages.length > 1
        ? tx(en: '${widget.messages.length} messages', pt: '${widget.messages.length} mensagens', es: '${widget.messages.length} mensajes')
        : first.preview.replaceAll('\n', ' ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.ink(0.12)),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.neonCyan, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppColors.ink(0.7), fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final groups = ref
        .watch(chatControllerProvider.select((chat) => chat.groups))
        .values
        .where((group) => group.canSend(userId) && group.name.toLowerCase().contains(_query.trim().toLowerCase()))
        .toList();
    final targets = [
      for (final group in groups) (id: group.id, name: group.name, photo: group.photoBytes, detail: tx(en: 'Group', pt: 'Grupo', es: 'Grupo')),
      for (final contact in ref.watch(contactsProvider).where((contact) => contact.matches(_query.trim())))
        (id: contact.id, name: contact.name, photo: contact.photo, detail: contact.friend.displayName),
    ];
    final notesName = tx(en: 'Saved messages', pt: 'Mensagens Salvas', es: 'Mensajes guardados');
    final query = _query.trim().toLowerCase();
    final showNotes =
        _textOnly && ref.watch(authControllerProvider.select((auth) => auth.session != null)) && (query.isEmpty || notesName.toLowerCase().contains(query));
    final count = targets.length + (showNotes ? 1 : 0);
    final field = InputDecoration(
      filled: true,
      fillColor: AppColors.background,
      hintStyle: TextStyle(color: AppColors.ink(0.38), fontSize: 13),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: AppColors.ink(0.12)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: AppColors.ink(0.12)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: AppColors.neonCyan),
      ),
    );
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.ink(0.12)),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        width: size.width >= 500 ? 460 : size.width - 32,
        height: size.height >= 700 ? 600 : size.height * 0.85,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tx(en: 'Forward to', pt: 'Encaminhar para', es: 'Reenviar a'),
                        style: TextStyle(color: AppColors.textPrimary, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tx(en: 'Choose the contacts to send to', pt: 'Escolha os contatos para enviar', es: 'Elige los contactos a los que enviar'),
                        style: TextStyle(color: AppColors.textPrimary.withValues(alpha: 0.6), fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                  icon: Icon(Icons.close, color: AppColors.ink(0.54), size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _preview(),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('forward_search'),
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
              decoration: field.copyWith(
                hintText: tx(en: 'Search contact...', pt: 'Buscar contato...', es: 'Buscar contacto...'),
                prefixIcon: Icon(Icons.search, color: AppColors.ink(0.38), size: 18),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: count == 0
                  ? Center(
                      child: Text(
                        tx(en: 'No contacts found.', pt: 'Nenhum contato encontrado.', es: 'No se encontraron contactos.'),
                        style: TextStyle(color: AppColors.ink(0.38), fontSize: 13),
                      ),
                    )
                  : ListView.builder(
                      itemCount: count,
                      itemBuilder: (context, index) {
                        if (showNotes && index == 0) {
                          final selected = _selected.contains(_notesTarget);
                          return ListTile(
                            key: const ValueKey('forward_saved_notes'),
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            onTap: () => _toggle(_notesTarget),
                            leading: CircleAvatar(
                              radius: 19,
                              backgroundColor: AppColors.neonCyan.withValues(alpha: 0.2),
                              child: Icon(Icons.bookmark_rounded, color: AppColors.neonCyan, size: 19),
                            ),
                            title: Text(
                              notesName,
                              style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 14),
                            ),
                            subtitle: Text(
                              tx(en: 'My notes', pt: 'Minhas notas', es: 'Mis notas'),
                              style: TextStyle(color: AppColors.ink(0.38), fontSize: 11),
                            ),
                            trailing: _checkbox(selected, () => _toggle(_notesTarget)),
                          );
                        }
                        final target = targets[index - (showNotes ? 1 : 0)];
                        return ListTile(
                          key: ValueKey('forward_${target.id}'),
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          onTap: () => _toggle(target.id),
                          leading: AppAvatar(photo: target.photo, name: target.name, radius: 19, backgroundColor: AppColors.neonCyan.withValues(alpha: 0.2)),
                          title: Text(
                            target.name,
                            style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 14),
                          ),
                          subtitle: Text(target.detail, style: TextStyle(color: AppColors.ink(0.38), fontSize: 11)),
                          trailing: _checkbox(_selected.contains(target.id), () => _toggle(target.id)),
                        );
                      },
                    ),
            ),
            Divider(color: AppColors.ink(0.1), height: 20),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _note,
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                    decoration: field.copyWith(
                      hintText: tx(en: 'Optional message...', pt: 'Mensagem opcional...', es: 'Mensaje opcional...'),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  key: const ValueKey('forward_send'),
                  onPressed: _selected.isEmpty || _sending ? null : _send,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.neonCyan,
                    disabledBackgroundColor: AppColors.neonCyan.withValues(alpha: 0.2),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 0,
                  ),
                  icon: _sending
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                      : const Icon(Icons.send_rounded, size: 16),
                  label: Text(
                    _selected.isEmpty
                        ? tx(en: 'Send', pt: 'Enviar', es: 'Enviar')
                        : tx(
                            en: 'Send (${math.min(_selected.length, 99)})',
                            pt: 'Enviar (${math.min(_selected.length, 99)})',
                            es: 'Enviar (${math.min(_selected.length, 99)})',
                          ),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
