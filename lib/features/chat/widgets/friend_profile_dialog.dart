import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_client.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../auth/providers/auth_providers.dart';
import '../models/contact.dart';
import '../providers/chat_providers.dart';
import '../providers/friends_providers.dart';
import 'contact_settings_dialogs.dart';
import 'conversation_media.dart';
import 'history_dialogs.dart';
import '../../security/widgets/ephemeral_settings_dialog.dart';
import '../../security/widgets/safety_number_dialog.dart';

Future<void> showFriendProfile(BuildContext context, {required String friendId, VoidCallback? onSearch, ValueChanged<String>? onOpenMessage}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _FriendProfileDialog(friendId: friendId, onSearch: onSearch, onOpenMessage: onOpenMessage),
    );

class _FriendProfileDialog extends ConsumerWidget {
  const _FriendProfileDialog({required this.friendId, this.onSearch, this.onOpenMessage});

  final String friendId;
  final VoidCallback? onSearch;
  final ValueChanged<String>? onOpenMessage;

  void _notify(BuildContext context, String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          Icon(Icons.check_circle_rounded, color: AppColors.neonCyan, size: 18),
          const SizedBox(width: 8),
          Flexible(child: Text(text)),
        ],
      ),
      backgroundColor: AppColors.surface,
      duration: const Duration(seconds: 2),
    ),
  );

  Future<bool> _confirm(BuildContext context, {required String title, required String body, required String action}) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.surfaceElevated,
          title: Text(
            title,
            style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
          ),
          content: Text(body, style: TextStyle(color: AppColors.textMuted)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
            ),
            ElevatedButton(
              key: const ValueKey('profile_action_confirm'),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.neonRed, foregroundColor: AppColors.textPrimary),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _block(BuildContext context, WidgetRef ref, Contact contact) async {
    final confirmed = await _confirm(
      context,
      title: tx(en: 'Block ${contact.name}?', pt: 'Bloquear ${contact.name}?', es: '¿Bloquear a ${contact.name}?'),
      body: tx(
        en: 'The friendship ends and this person can no longer message you or send requests.',
        pt: 'A amizade é desfeita e essa pessoa não poderá mais enviar mensagens nem pedidos.',
        es: 'La amistad termina y esta persona ya no podrá enviarte mensajes ni solicitudes.',
      ),
      action: tx(en: 'Block', pt: 'Bloquear', es: 'Bloquear'),
    );
    if (!confirmed || !context.mounted) return;
    final error = await ref.read(friendsProvider.notifier).block(contact.id);
    if (!context.mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(txError(error))));
      return;
    }
    Navigator.pop(context);
  }

  Future<void> _clear(BuildContext context, WidgetRef ref, Contact contact) async {
    final confirmed = await _confirm(
      context,
      title: tx(en: 'Clear chat', pt: 'Limpar Conversa', es: 'Vaciar chat'),
      body: tx(
        en: 'All messages with ${contact.name} will be deleted from this device.',
        pt: 'Todas as mensagens com ${contact.name} serão apagadas deste dispositivo.',
        es: 'Todos los mensajes con ${contact.name} se borrarán de este dispositivo.',
      ),
      action: tx(en: 'Clear all', pt: 'Limpar Tudo', es: 'Vaciar todo'),
    );
    if (confirmed) ref.read(chatControllerProvider.notifier).deleteConversations([contact.id]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contact = ref.watch(contactProvider(friendId));
    if (contact == null) return const SizedBox.shrink();
    final messages = ref.watch(chatControllerProvider.select((chat) => chat.messagesFor(friendId)));
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
    final desktop = MediaQuery.sizeOf(context).width >= 600;
    final width = math.min(480.0, MediaQuery.sizeOf(context).width - (desktop ? 80 : 32));
    final handle = contact.friend.displayName;
    final presence = contact.presence;
    Widget action(IconData icon, String label, Color color, VoidCallback onTap, {Key? key}) => TextButton.icon(
      key: key,
      onPressed: onTap,
      icon: Icon(icon, size: 16, color: color),
      label: Text(label, style: TextStyle(color: color)),
    );
    return Dialog(
      backgroundColor: AppColors.mainBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(desktop ? 20 : 16),
        side: BorderSide(color: AppColors.ink(0.12), width: 0.8),
      ),
      insetPadding: EdgeInsets.symmetric(horizontal: desktop ? 40 : 16, vertical: desktop ? 40 : 24),
      child: SizedBox(
        width: width,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: AppColors.ink(0.1))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      tx(en: 'Contact profile', pt: 'Perfil do Contato', es: 'Perfil del contacto'),
                      style: TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    IconButton(
                      tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                      icon: Icon(Icons.close_rounded, color: AppColors.ink(0.7), size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Column(
                    children: [
                      Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          AppAvatar(photo: contact.photo, name: contact.name, radius: 46),
                          Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: presence.color,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.mainBackground, width: 3),
                              boxShadow: presence.isReachable
                                  ? [BoxShadow(color: presence.color.withValues(alpha: 0.6), blurRadius: 8, spreadRadius: 2)]
                                  : null,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        contact.name,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: nameStyle(contact, TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.bold)),
                      ),
                      if (contact.nicknamed)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            tx(en: 'Name: ${contact.realName}', pt: 'Nome: ${contact.realName}', es: 'Nombre: ${contact.realName}'),
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                          ),
                        ),
                      TextButton.icon(
                        key: const ValueKey('profile_nickname'),
                        onPressed: () => showNicknameDialog(context, contact),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: Text(
                          contact.nicknamed
                              ? tx(en: 'Change nickname', pt: 'Alterar apelido', es: 'Cambiar apodo')
                              : tx(en: 'Set nickname', pt: 'Definir apelido', es: 'Poner apodo'),
                        ),
                      ),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          action(
                            contact.mute == null ? Icons.volume_off_outlined : Icons.volume_up_outlined,
                            contact.mute == null
                                ? tx(en: 'Mute', pt: 'Silenciar', es: 'Silenciar')
                                : tx(en: 'Muted: change', pt: 'Silenciado: alterar', es: 'Silenciado: cambiar'),
                            AppColors.neonCyan,
                            () => showMuteDialog(context, contact),
                            key: const ValueKey('profile_mute'),
                          ),
                          action(
                            Icons.timer_outlined,
                            tx(en: 'Disappearing', pt: 'Temporárias', es: 'Temporales'),
                            AppColors.neonCyan,
                            () => EphemeralSettingsDialog.showForConversation(context, ref, contact.id),
                            key: const ValueKey('profile_ephemeral'),
                          ),
                          action(
                            Icons.verified_user_outlined,
                            tx(en: 'Safety number', pt: 'Segurança', es: 'Seguridad'),
                            AppColors.neonCyan,
                            () => SafetyNumberDialog.showForPeer(context, ref, peerId: contact.id, peerName: contact.name),
                            key: const ValueKey('profile_safety_number'),
                          ),
                          action(
                            Icons.ios_share,
                            tx(en: 'Export chat', pt: 'Exportar conversa', es: 'Exportar conversación'),
                            AppColors.neonCyan,
                            () => showExportConversation(context, ref, contact),
                            key: const ValueKey('profile_export'),
                          ),
                          action(
                            Icons.flag_outlined,
                            tx(en: 'Report', pt: 'Denunciar', es: 'Denunciar'),
                            Colors.redAccent,
                            () => showDialog<void>(
                              context: context,
                              builder: (_) => _ReportDialog(contact: contact),
                            ),
                            key: const ValueKey('profile_report'),
                          ),
                          action(
                            Icons.block,
                            tx(en: 'Block', pt: 'Bloquear', es: 'Bloquear'),
                            Colors.redAccent,
                            () => _block(context, ref, contact),
                            key: const ValueKey('profile_block'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: handle));
                          _notify(context, tx(en: 'Handle copied: $handle', pt: 'Handler copiado: $handle', es: 'Handle copiado: $handle'));
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.neonCyan.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.neonCyan.withValues(alpha: 0.25), width: 0.8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  handle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: AppColors.neonCyan, fontSize: 13, fontWeight: FontWeight.w600),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(Icons.copy_rounded, size: 14, color: AppColors.neonCyan),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(color: presence.color, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            presence.label,
                            style: TextStyle(color: presence.isReachable ? presence.color : AppColors.textSecondary, fontSize: 13, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                      if (contact.note.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.textPrimary.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.ink(0.12)),
                          ),
                          child: Text(
                            contact.note,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textMuted, fontSize: 13, fontStyle: FontStyle.italic),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      if (onSearch != null)
                        _QuickAction(
                          icon: Icons.search_rounded,
                          label: tx(en: 'Search', pt: 'Pesquisar', es: 'Buscar'),
                          color: AppColors.neonCyan,
                          onTap: () {
                            Navigator.pop(context);
                            onSearch!();
                          },
                        ),
                      const SizedBox(height: 16),
                      ConversationStatsCard(stats: ConversationStats.of(messages)),
                      const SizedBox(height: 16),
                      SharedMediaStrip(media: sharedMedia(messages), files: sharedFiles(messages), holders: [friendId, ?userId], onOpenMessage: onOpenMessage),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          key: const ValueKey('profile_clear_chat'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.neonRed,
                            side: BorderSide(color: AppColors.neonRed.withValues(alpha: 0.4)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                          label: Text(tx(en: 'Clear chat history', pt: 'Limpar histórico da conversa', es: 'Borrar historial del chat')),
                          onPressed: () => _clear(context, ref, contact),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, required this.color, required this.onTap});

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                border: Border.all(color: color.withValues(alpha: 0.4)),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 6),
            Text(label, style: TextStyle(color: AppColors.ink(0.7), fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _ReportDialog extends ConsumerStatefulWidget {
  const _ReportDialog({required this.contact});

  final Contact contact;

  @override
  ConsumerState<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends ConsumerState<_ReportDialog> {
  String _reason = 'spam';
  bool _block = false;
  bool _includeMessages = true;
  bool _sending = false;

  static Map<String, String> get _reasons => {
    'spam': tx(en: 'Spam', pt: 'Spam', es: 'Spam'),
    'harassment': tx(en: 'Harassment', pt: 'Assédio', es: 'Acoso'),
    'scam': tx(en: 'Scam', pt: 'Golpe', es: 'Estafa'),
    'illegal': tx(en: 'Illegal content', pt: 'Conteúdo ilegal', es: 'Contenido ilegal'),
    'other': tx(en: 'Other', pt: 'Outro', es: 'Otro'),
  };

  List<Map<String, dynamic>> _recentReceived() {
    final myId = ref.read(authControllerProvider).session?.userId ?? '';
    final all = ref.read(chatControllerProvider).messagesFor(widget.contact.id);
    final received = all.where((m) => m.senderId != myId && !m.deleted && m.text.isNotEmpty).toList();
    final last = received.length > 10 ? received.sublist(received.length - 10) : received;
    return [
      for (final m in last) {'id': m.id, 'sender_id': m.senderId, 'text': m.text, 'timestamp': m.sentAt},
    ];
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final messages = _includeMessages ? _recentReceived() : <Map<String, dynamic>>[];
      final body = <String, dynamic>{'reported_id': widget.contact.id, 'reason': _reason};
      if (messages.isNotEmpty) body['messages'] = messages;
      await ref.read(apiClientProvider).post('/api/social/reports', body: body);
      if (_block) await ref.read(friendsProvider.notifier).block(widget.contact.id);
      if (!mounted) return;
      Navigator.pop(context);
      final count = messages.length;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            count > 0
                ? tx(en: 'Report sent with $count message(s)', pt: 'Denúncia enviada com $count mensagem(ns)', es: 'Denuncia enviada con $count mensaje(s)')
                : tx(en: 'Report sent', pt: 'Denúncia enviada', es: 'Denuncia enviada'),
          ),
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _sending = false);
      messenger.showSnackBar(SnackBar(content: Text(txError(error.errorCode))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surfaceElevated,
      title: Text(
        tx(en: 'Report ${widget.contact.name}', pt: 'Denunciar ${widget.contact.name}', es: 'Denunciar a ${widget.contact.name}'),
        style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
      ),
      content: SizedBox(
        width: 380,
        child: RadioGroup<String>(
          groupValue: _reason,
          onChanged: (value) => setState(() => _reason = value ?? _reason),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in _reasons.entries)
                RadioListTile<String>(
                  value: entry.key,
                  title: Text(entry.value, style: TextStyle(color: AppColors.textPrimary)),
                  activeColor: AppColors.neonCyan,
                ),
              CheckboxListTile(
                value: _includeMessages,
                onChanged: (value) => setState(() => _includeMessages = value ?? true),
                activeColor: AppColors.neonCyan,
                title: Text(
                  tx(en: 'Include recent messages', pt: 'Incluir mensagens recentes', es: 'Incluir mensajes recientes'),
                  style: TextStyle(color: AppColors.textPrimary),
                ),
              ),
              CheckboxListTile(
                value: _block,
                onChanged: (value) => setState(() => _block = value ?? false),
                activeColor: AppColors.neonCyan,
                title: Text(
                  tx(en: 'Also block this person', pt: 'Bloquear também esta pessoa', es: 'Bloquear también a esta persona'),
                  style: TextStyle(color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        ElevatedButton(
          key: const ValueKey('report_send'),
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.neonRed, foregroundColor: AppColors.textPrimary),
          onPressed: _sending ? null : _send,
          child: Text(tx(en: 'Send report', pt: 'Enviar denúncia', es: 'Enviar denuncia')),
        ),
      ],
    );
  }
}
