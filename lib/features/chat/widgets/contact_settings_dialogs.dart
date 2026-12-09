import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../models/contact.dart';
import '../models/contact_settings.dart';
import '../providers/chat_providers.dart';

TextStyle nameStyle(Contact? contact, TextStyle base) => contact?.nicknamed ?? false ? base.copyWith(fontStyle: FontStyle.italic) : base;

Future<void> showNicknameDialog(BuildContext context, Contact contact) => showDialog<void>(
  context: context,
  builder: (_) => _NicknameDialog(contact: contact),
);

Future<void> showMuteDialog(BuildContext context, Contact contact) => showDialog<void>(
  context: context,
  builder: (_) => _MuteDialog(contact: contact),
);

String muteSummary(Mute mute) {
  final what = mute.messages && mute.calls
      ? tx(en: 'Messages and calls', pt: 'Mensagens e ligações', es: 'Mensajes y llamadas')
      : mute.messages
      ? tx(en: 'Messages', pt: 'Mensagens', es: 'Mensajes')
      : tx(en: 'Calls', pt: 'Ligações', es: 'Llamadas');
  if (mute.until == 0) return '$what · ${tx(en: 'always', pt: 'sempre', es: 'siempre')}';
  final until = DateTime.fromMillisecondsSinceEpoch(mute.until);
  final clock = '${until.hour.toString().padLeft(2, '0')}:${until.minute.toString().padLeft(2, '0')}';
  final date = '${until.day.toString().padLeft(2, '0')}/${until.month.toString().padLeft(2, '0')}';
  return '$what · ${tx(en: 'until $date $clock', pt: 'até $date $clock', es: 'hasta $date $clock')}';
}

class _NicknameDialog extends ConsumerStatefulWidget {
  const _NicknameDialog({required this.contact});

  final Contact contact;

  @override
  ConsumerState<_NicknameDialog> createState() => _NicknameDialogState();
}

class _NicknameDialogState extends ConsumerState<_NicknameDialog> {
  late final _controller = TextEditingController(text: widget.contact.nickname);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save(String value) {
    ref.read(chatControllerProvider.notifier).setNickname(widget.contact.id, value);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final real = widget.contact.realName;
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(
        tx(en: 'Nickname', pt: 'Apelido', es: 'Apodo'),
        style: const TextStyle(color: Colors.white),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tx(
                en: 'Name: $real. Only you see this nickname; they are not notified.',
                pt: 'Nome: $real. Só você vê este apelido; a pessoa não é avisada.',
                es: 'Nombre: $real. Solo tú ves este apodo; no se le avisa.',
              ),
              style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('nickname_field'),
              controller: _controller,
              autofocus: true,
              maxLength: Nickname.maxLength,
              textInputAction: TextInputAction.done,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                labelText: tx(en: 'Nickname', pt: 'Apelido', es: 'Apodo'),
                hintText: tx(en: 'E.g. Mom, Boss', pt: 'Ex.: Mãe, Chefe', es: 'Ej.: Mamá, Jefe'),
              ),
              onSubmitted: _save,
            ),
          ],
        ),
      ),
      actions: [
        if (widget.contact.nicknamed)
          TextButton(
            key: const ValueKey('nickname_remove'),
            onPressed: () => _save(''),
            child: Text(
              tx(en: 'Remove nickname', pt: 'Remover apelido', es: 'Quitar apodo'),
              style: const TextStyle(color: AppColors.neonRed),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        FilledButton(
          key: const ValueKey('nickname_save'),
          onPressed: () => _save(_controller.text),
          child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
        ),
      ],
    );
  }
}

class _MuteDialog extends ConsumerStatefulWidget {
  const _MuteDialog({required this.contact});

  final Contact contact;

  @override
  ConsumerState<_MuteDialog> createState() => _MuteDialogState();
}

class _MuteDialogState extends ConsumerState<_MuteDialog> {
  late bool _messages = widget.contact.mute?.messages ?? true;
  late bool _calls = widget.contact.mute?.calls ?? true;
  int _duration = Mute.durations.length - 1;

  String _label(Duration? duration) => switch (duration?.inHours) {
    null => tx(en: 'Always', pt: 'Sempre', es: 'Siempre'),
    1 => tx(en: '1 hour', pt: '1 hora', es: '1 hora'),
    8 => tx(en: '8 hours', pt: '8 horas', es: '8 horas'),
    _ => tx(en: '1 week', pt: '1 semana', es: '1 semana'),
  };

  @override
  Widget build(BuildContext context) {
    final chat = ref.read(chatControllerProvider.notifier);
    final name = widget.contact.name;
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(
        tx(en: 'Mute $name', pt: 'Silenciar $name', es: 'Silenciar a $name'),
        style: const TextStyle(color: Colors.white, fontSize: 16),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tx(
                en: 'Messages still arrive and calls show as missed, just without sound or alerts. They are not notified.',
                pt: 'As mensagens continuam chegando e as ligações ficam como perdidas, só sem som nem aviso. A pessoa não é avisada.',
                es: 'Los mensajes siguen llegando y las llamadas quedan como perdidas, solo sin sonido ni aviso. No se le avisa.',
              ),
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
            CheckboxListTile(
              key: const ValueKey('mute_messages'),
              contentPadding: EdgeInsets.zero,
              activeColor: AppColors.neonCyan,
              title: Text(
                tx(en: 'Messages', pt: 'Mensagens', es: 'Mensajes'),
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
              value: _messages,
              onChanged: (value) => setState(() => _messages = value ?? false),
            ),
            CheckboxListTile(
              key: const ValueKey('mute_calls'),
              contentPadding: EdgeInsets.zero,
              activeColor: AppColors.neonCyan,
              title: Text(
                tx(en: 'Calls', pt: 'Ligações', es: 'Llamadas'),
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
              value: _calls,
              onChanged: (value) => setState(() => _calls = value ?? false),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (index, duration) in Mute.durations.indexed)
                  ChoiceChip(
                    key: ValueKey('mute_duration_$index'),
                    label: Text(_label(duration)),
                    selected: _duration == index,
                    onSelected: (_) => setState(() => _duration = index),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        if (widget.contact.mute != null)
          TextButton(
            key: const ValueKey('mute_remove'),
            onPressed: () {
              chat.unmute(widget.contact.id);
              Navigator.pop(context);
            },
            child: Text(
              tx(en: 'Unmute', pt: 'Reativar som', es: 'Reactivar sonido'),
              style: const TextStyle(color: AppColors.neonCyan),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        FilledButton(
          key: const ValueKey('mute_save'),
          onPressed: _messages || _calls
              ? () {
                  chat.mute(widget.contact.id, messages: _messages, calls: _calls, duration: Mute.durations[_duration]);
                  Navigator.pop(context);
                }
              : null,
          child: Text(tx(en: 'Mute', pt: 'Silenciar', es: 'Silenciar')),
        ),
      ],
    );
  }
}

class MutedFriendsSection extends ConsumerWidget {
  const MutedFriendsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = ref.watch(contactsProvider).where((contact) => contact.mute != null).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tx(
            en: 'To mute someone, open their profile in the chat and choose "Mute". Muted people appear here.',
            pt: 'Para silenciar alguém, abra o perfil dele na conversa e escolha "Silenciar". Quem está silenciado aparece aqui.',
            es: 'Para silenciar a alguien, abre su perfil en la conversación y elige "Silenciar". Quien está silenciado aparece aquí.',
          ),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        if (muted.isEmpty)
          Text(
            key: const ValueKey('muted_empty'),
            tx(en: 'Nobody muted.', pt: 'Ninguém silenciado.', es: 'Nadie silenciado.'),
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
          )
        else
          for (final contact in muted)
            ListTile(
              key: ValueKey('muted_${contact.id}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.volume_off, color: Colors.orangeAccent, size: 20),
              title: Text(contact.name, style: nameStyle(contact, const TextStyle(color: Colors.white, fontSize: 13))),
              subtitle: Text(muteSummary(contact.mute!), style: const TextStyle(color: AppColors.textSecondary, fontSize: 11)),
              trailing: TextButton(
                key: ValueKey('unmute_${contact.id}'),
                onPressed: () => ref.read(chatControllerProvider.notifier).unmute(contact.id),
                child: Text(
                  tx(en: 'Unmute', pt: 'Reativar', es: 'Reactivar'),
                  style: const TextStyle(color: AppColors.neonCyan),
                ),
              ),
            ),
      ],
    );
  }
}
