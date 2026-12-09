import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/file_export.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/lock/app_lock.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../../home/widgets/account_menus.dart';
import '../../lock/app_lock_card.dart';
import '../../lock/lock_screen.dart';
import '../models/contact.dart';
import '../providers/chat_providers.dart';
import '../services/history_archive.dart';
import '../services/whatsapp_import_service.dart';

String get _unencryptedWarning => tx(
  en: 'The exported file is NOT encrypted: anyone who opens it can read the chats. Keep it somewhere safe and delete it when you no longer need it. Only text and data are exported; photos, audio and files appear by name.',
  pt: 'O arquivo exportado NÃO é cifrado: quem o abrir lê as conversas. Guarde em lugar seguro e apague quando não precisar mais. Só o texto e os dados saem; fotos, áudios e arquivos aparecem pelo nome.',
  es: 'El archivo exportado NO está cifrado: quien lo abra lee las conversaciones. Guárdalo en un lugar seguro y bórralo cuando ya no lo necesites. Solo salen el texto y los datos; las fotos, audios y archivos aparecen por el nombre.',
);

Future<bool> confirmWithPinIfLocked(BuildContext context, WidgetRef ref) async {
  final lock = ref.read(appLockProvider);
  if (!lock.enabled) return true;
  final pin = await askCurrentPin(context, tx(en: 'Enter the PIN to export', pt: 'Digite o PIN para exportar', es: 'Escribe el PIN para exportar'));
  if (pin == null) return false;
  final result = await lock.confirm(pin);
  if (result == PinResult.ok) return true;
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result == PinResult.wait
              ? tx(en: 'Too many tries. Wait a moment.', pt: 'Muitas tentativas. Espere um pouco.', es: 'Demasiados intentos. Espera un momento.')
              : tx(en: 'Wrong PIN.', pt: 'PIN incorreto.', es: 'PIN incorrecto.'),
        ),
        backgroundColor: AppColors.neonRed,
      ),
    );
  }
  return false;
}

String Function(String) _names(WidgetRef ref) {
  final contacts = {for (final contact in ref.read(contactsProvider)) contact.id: contact.name};
  return (senderId) => contacts[senderId] ?? senderId;
}

Future<void> showExportConversation(BuildContext context, WidgetRef ref, Contact contact) async {
  final json = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(
        tx(en: 'Export chat', pt: 'Exportar conversa', es: 'Exportar conversación'),
        style: const TextStyle(color: Colors.white, fontSize: 16),
      ),
      content: Text(
        _unencryptedWarning,
        key: const ValueKey('export_warning'),
        style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        OutlinedButton(key: const ValueKey('export_json'), onPressed: () => Navigator.pop(dialogContext, true), child: const Text('JSON (.json)')),
        FilledButton(
          key: const ValueKey('export_text'),
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(tx(en: 'Readable text (.txt)', pt: 'Texto legível (.txt)', es: 'Texto legible (.txt)')),
        ),
      ],
    ),
  );
  if (json == null || !context.mounted || !await confirmWithPinIfLocked(context, ref) || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final userId = ref.read(authControllerProvider).session?.userId ?? '';
  final now = DateTime.now();
  final chat = ConversationExport(peerId: contact.id, title: contact.name, messages: ref.read(chatControllerProvider).messagesFor(contact.id));
  try {
    final path = await saveFile(
      HistoryArchive.conversationFileName(contact.name, now, json: json),
      HistoryArchive.conversationFile(chat, json: json, userId: userId, myName: ref.read(ownIdentityProvider).name, nameOf: _names(ref), now: now),
      private: true,
    );
    messenger.showSnackBar(
      SnackBar(
        content: Text(tx(en: 'Chat exported: $path', pt: 'Conversa exportada: $path', es: 'Conversación exportada: $path')),
      ),
    );
  } on Exception {
    messenger.showSnackBar(
      SnackBar(
        content: Text(tx(en: 'Could not export right now.', pt: 'Não foi possível exportar agora.', es: 'No se pudo exportar ahora.')),
        backgroundColor: AppColors.neonRed,
      ),
    );
  }
}

Future<void> showExportGroup(BuildContext context, WidgetRef ref, String groupId, String groupName) async {
  final json = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(
        tx(en: 'Export chat', pt: 'Exportar conversa', es: 'Exportar conversación'),
        style: const TextStyle(color: Colors.white, fontSize: 16),
      ),
      content: Text(
        _unencryptedWarning,
        key: const ValueKey('export_warning'),
        style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        OutlinedButton(key: const ValueKey('export_json'), onPressed: () => Navigator.pop(dialogContext, true), child: const Text('JSON (.json)')),
        FilledButton(
          key: const ValueKey('export_text'),
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(tx(en: 'Readable text (.txt)', pt: 'Texto legível (.txt)', es: 'Texto legible (.txt)')),
        ),
      ],
    ),
  );
  if (json == null || !context.mounted || !await confirmWithPinIfLocked(context, ref) || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final userId = ref.read(authControllerProvider).session?.userId ?? '';
  final now = DateTime.now();
  final chat = ConversationExport(peerId: groupId, title: groupName, messages: ref.read(chatControllerProvider).messagesFor(groupId));
  try {
    final path = await saveFile(
      HistoryArchive.conversationFileName(groupName, now, json: json),
      HistoryArchive.conversationFile(chat, json: json, userId: userId, myName: ref.read(ownIdentityProvider).name, nameOf: _names(ref), now: now),
      private: true,
    );
    messenger.showSnackBar(
      SnackBar(
        content: Text(tx(en: 'Chat exported: $path', pt: 'Conversa exportada: $path', es: 'Conversación exportada: $path')),
      ),
    );
  } on Exception {
    messenger.showSnackBar(
      SnackBar(
        content: Text(tx(en: 'Could not export right now.', pt: 'Não foi possível exportar agora.', es: 'No se pudo exportar ahora.')),
        backgroundColor: AppColors.neonRed,
      ),
    );
  }
}

class HistorySection extends ConsumerStatefulWidget {
  const HistorySection({super.key});

  @override
  ConsumerState<HistorySection> createState() => _HistorySectionState();
}

class _HistorySectionState extends ConsumerState<HistorySection> {
  bool _busy = false;

  void _say(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: error ? AppColors.neonRed : null));
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<ConversationExport> _chats() {
    final chat = ref.read(chatControllerProvider);
    final contacts = {for (final contact in ref.read(contactsProvider)) contact.id: contact.name};
    final userId = ref.read(authControllerProvider).session?.userId;
    return [
      for (final entry in chat.conversations.entries)
        if (entry.key != userId && entry.value.isNotEmpty)
          ConversationExport(peerId: entry.key, title: contacts[entry.key] ?? entry.key, messages: entry.value),
    ];
  }

  Future<void> _exportAll() async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(
          tx(en: 'Export all history', pt: 'Exportar todo o histórico', es: 'Exportar todo el historial'),
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
        content: Text(_unencryptedWarning, style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('history_continue'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tx(en: 'Continue', pt: 'Continuar', es: 'Continuar')),
          ),
        ],
      ),
    );
    if (proceed != true || !mounted || !await confirmWithPinIfLocked(context, ref)) return;
    await _run(() async {
      final now = DateTime.now();
      try {
        final bytes = HistoryArchive.allChatsZip(
          _chats(),
          userId: ref.read(authControllerProvider).session?.userId ?? '',
          myName: ref.read(ownIdentityProvider).name,
          nameOf: _names(ref),
          now: now,
        );
        final path = await saveFile(HistoryArchive.zipFileName(now), bytes, private: true);
        _say(tx(en: 'History exported: $path', pt: 'Histórico exportado: $path', es: 'Historial exportado: $path'));
      } on Exception {
        _say(tx(en: 'Could not export right now.', pt: 'Não foi possível exportar agora.', es: 'No se pudo exportar ahora.'), error: true);
      }
    });
  }

  Future<void> _createBackup() async {
    if (!await confirmWithPinIfLocked(context, ref) || !mounted) return;
    final password = await showDialog<String>(context: context, builder: (_) => const _PasswordDialog(confirm: true));
    if (password == null || !mounted) return;
    await _run(() async {
      final userId = ref.read(authControllerProvider).session?.userId ?? '';
      final chat = ref.read(chatControllerProvider);
      final now = DateTime.now();
      try {
        final bytes = await HistoryArchive.createBackup(
          password: password,
          userId: userId,
          conversations: chat.conversations,
          nicknames: chat.nicknames,
          now: now,
        );
        final path = await saveFile(HistoryArchive.backupFileName(now), bytes, private: true);
        _say(
          tx(
            en: 'Backup created: $path. Keep the password: without it it cannot be opened.',
            pt: 'Backup criado: $path. Guarde a senha: sem ela não dá para abrir.',
            es: 'Copia creada: $path. Guarda la contraseña: sin ella no se puede abrir.',
          ),
        );
      } on Exception {
        _say(
          tx(en: 'Could not create the backup right now.', pt: 'Não foi possível criar o backup agora.', es: 'No se pudo crear la copia ahora.'),
          error: true,
        );
      }
    });
  }

  String _problem(BackupProblem problem) => switch (problem) {
    BackupProblem.notBackup => tx(
      en: 'This file is not an NullPeer backup.',
      pt: 'Este arquivo não é um backup do NullPeer.',
      es: 'Este archivo no es una copia de NullPeer.',
    ),
    BackupProblem.newerVersion => tx(
      en: 'This backup is from a newer app version. Update NullPeer.',
      pt: 'Este backup é de uma versão mais nova do app. Atualize o NullPeer.',
      es: 'Esta copia es de una versión más nueva de la app. Actualiza NullPeer.',
    ),
    BackupProblem.tooLarge => tx(
      en: 'The file is too large to be a backup.',
      pt: 'O arquivo é grande demais para ser um backup.',
      es: 'El archivo es demasiado grande para ser una copia.',
    ),
    BackupProblem.wrongPassword => tx(
      en: 'Wrong password, or the file is damaged.',
      pt: 'Senha incorreta, ou o arquivo está danificado.',
      es: 'Contraseña incorrecta, o el archivo está dañado.',
    ),
    BackupProblem.malformed => tx(
      en: 'The file opens, but it is not a valid NullPeer backup.',
      pt: 'O arquivo abre, mas não é um backup válido do NullPeer.',
      es: 'El archivo se abre, pero no es una copia válida de NullPeer.',
    ),
    BackupProblem.otherAccount => tx(
      en: 'This backup is from another account. It can only be restored on the account that created it.',
      pt: 'Este backup é de outra conta. Só dá para restaurar na conta que o criou.',
      es: 'Esta copia es de otra cuenta. Solo se puede restaurar en la cuenta que la creó.',
    ),
  };

  Future<void> _restore() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'NullPeer backup', extensions: ['npbackup'], mimeTypes: ['application/octet-stream'], uniformTypeIdentifiers: ['public.data']),
      ],
    );
    if (file == null || !mounted) return;
    if (await file.length() > HistoryArchive.maxBackupSize) return _say(_problem(BackupProblem.tooLarge), error: true);
    if (!mounted) return;
    final password = await showDialog<String>(context: context, builder: (_) => const _PasswordDialog(confirm: false));
    if (password == null || !mounted) return;
    await _run(() async {
      try {
        final contents = await HistoryArchive.openBackup(
          await file.readAsBytes(),
          password: password,
          userId: ref.read(authControllerProvider).session?.userId ?? '',
        );
        final (chats, messages, skipped) = ref.read(chatControllerProvider.notifier).restore(contents.conversations, contents.nicknames);
        _say(
          tx(
            en: '$messages messages restored in $chats chats ($skipped already existed or do not come back).',
            pt: '$messages mensagens restauradas em $chats conversas ($skipped já existiam ou não voltam).',
            es: '$messages mensajes restaurados en $chats conversaciones ($skipped ya existían o no vuelven).',
          ),
        );
      } on BackupException catch (error) {
        _say(_problem(error.problem), error: true);
      } on Exception {
        _say(tx(en: 'Could not do it right now.', pt: 'Não foi possível agora.', es: 'No se pudo ahora.'), error: true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final buttonStyle = OutlinedButton.styleFrom(
      foregroundColor: AppColors.neonCyan,
      side: BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.5)),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tx(
            en: 'Saves all your chats in a .zip file (one text per chat and a general JSON). To export just one chat, open its profile and choose "Export chat".',
            pt: 'Guarda todas as suas conversas num arquivo .zip (um texto por conversa e um JSON geral). Para exportar só uma conversa, abra o perfil dela e escolha "Exportar conversa".',
            es: 'Guarda todas tus conversaciones en un archivo .zip (un texto por conversación y un JSON general). Para exportar solo una, abre su perfil y elige "Exportar conversación".',
          ),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const ValueKey('history_export'),
            style: buttonStyle,
            onPressed: _busy ? null : _exportAll,
            icon: const Icon(Icons.ios_share, size: 18),
            label: Text(tx(en: 'Export all chats (.zip)', pt: 'Exportar todas as conversas (.zip)', es: 'Exportar todas las conversaciones (.zip)')),
          ),
        ),
        const Divider(color: AppColors.border, height: 28),
        Text(
          tx(
            en: 'Password-encrypted backup (.npbackup): to keep your chats and bring them back if you lose the device. Messages and data only; photos and files come back only while whoever sent them still has them. Restores only on the same account and does not touch what already exists here.',
            pt: 'Backup cifrado com senha (.npbackup): para guardar as conversas e voltar com elas se perder o aparelho. Mensagens e dados; fotos e arquivos só voltam enquanto quem enviou ainda os tiver. Restaura só na mesma conta e não mexe no que já existe aqui.',
            es: 'Copia cifrada con contraseña (.npbackup): para guardar tus conversaciones y recuperarlas si pierdes el dispositivo. Mensajes y datos; las fotos y archivos solo vuelven mientras quien los envió aún los tenga. Restaura solo en la misma cuenta y no toca lo que ya existe aquí.',
          ),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('backup_create'),
              style: buttonStyle,
              onPressed: _busy ? null : _createBackup,
              icon: const Icon(Icons.lock_outline, size: 18),
              label: Text(tx(en: 'Create encrypted backup', pt: 'Criar backup cifrado', es: 'Crear copia cifrada')),
            ),
            OutlinedButton.icon(
              key: const ValueKey('backup_restore'),
              style: buttonStyle,
              onPressed: _busy ? null : _restore,
              icon: const Icon(Icons.settings_backup_restore, size: 18),
              label: Text(tx(en: 'Restore backup', pt: 'Restaurar backup', es: 'Restaurar copia')),
            ),
          ],
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: LinearProgressIndicator(color: AppColors.neonCyan, backgroundColor: AppColors.border),
          ),
      ],
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.confirm});

  final bool confirm;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  void _submit() {
    final password = _password.text;
    final String? error;
    if (widget.confirm && password.length < HistoryArchive.minPasswordLength) {
      error = tx(
        en: 'Use at least ${HistoryArchive.minPasswordLength} characters.',
        pt: 'Use pelo menos ${HistoryArchive.minPasswordLength} caracteres.',
        es: 'Usa al menos ${HistoryArchive.minPasswordLength} caracteres.',
      );
    } else if (widget.confirm && password != _repeat.text) {
      error = tx(en: 'The passwords do not match.', pt: 'As senhas não são iguais.', es: 'Las contraseñas no coinciden.');
    } else if (password.isEmpty) {
      error = tx(en: 'Type the password.', pt: 'Digite a senha.', es: 'Escribe la contraseña.');
    } else {
      error = null;
    }
    if (error == null) {
      Navigator.pop(context, password);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: AppColors.surface,
    title: Text(
      tx(en: 'Backup password', pt: 'Senha do backup', es: 'Contraseña de la copia'),
      style: const TextStyle(color: Colors.white, fontSize: 16),
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.confirm)
          Text(
            tx(
              en: 'There is no way to recover this password. Without it, the backup cannot be opened.',
              pt: 'Não há como recuperar esta senha. Sem ela, o backup não abre.',
              es: 'No hay forma de recuperar esta contraseña. Sin ella, la copia no se abre.',
            ),
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        TextField(
          key: const ValueKey('backup_password'),
          controller: _password,
          autofocus: true,
          obscureText: true,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            labelText: tx(en: 'Password', pt: 'Senha', es: 'Contraseña'),
            errorText: widget.confirm ? null : _error,
          ),
          onSubmitted: (_) => widget.confirm ? null : _submit(),
        ),
        if (widget.confirm)
          TextField(
            key: const ValueKey('backup_password_repeat'),
            controller: _repeat,
            obscureText: true,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              labelText: tx(en: 'Repeat the password', pt: 'Repita a senha', es: 'Repite la contraseña'),
              errorText: _error,
            ),
            onSubmitted: (_) => _submit(),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
      ),
      FilledButton(
        key: const ValueKey('backup_password_confirm'),
        onPressed: _submit,
        child: Text(tx(en: 'Continue', pt: 'Continuar', es: 'Continuar')),
      ),
    ],
  );
}

Future<void> showImportWhatsAppDialog(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(label: 'WhatsApp export', extensions: ['txt', 'zip']),
    ],
  );
  if (result == null || !context.mounted) return;
  final path = result.path;
  final bytes = await File(path).readAsBytes();
  final chat = path.toLowerCase().endsWith('.zip')
      ? WhatsAppImportService.parseZip(Uint8List.fromList(bytes), defaultTitle: 'WhatsApp')
      : WhatsAppImportService.parseText(utf8.decode(bytes, allowMalformed: true), defaultTitle: 'WhatsApp');
  if (chat == null || chat.messages.isEmpty) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          tx(
            en: 'Could not read the WhatsApp export.',
            pt: 'Não foi possível ler a exportação do WhatsApp.',
            es: 'No se pudo leer la exportación de WhatsApp.',
          ),
        ),
        backgroundColor: AppColors.neonRed,
      ),
    );
    return;
  }
  if (!context.mounted) return;
  final first = chat.messages.first;
  final last = chat.messages.last;
  final imported = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.surfaceElevated,
      title: Text(chat.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tx(en: '${chat.messages.length} messages', pt: '${chat.messages.length} mensagens', es: '${chat.messages.length} mensajes')),
          const SizedBox(height: 12),
          Text(first.text, style: Theme.of(dialogContext).textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
          Text(last.text, style: Theme.of(dialogContext).textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        FilledButton(
          key: const ValueKey('whatsapp_import_confirm'),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(tx(en: 'Import', pt: 'Importar', es: 'Importar')),
        ),
      ],
    ),
  );
  if (imported != true) return;
  final peerId = ref.read(chatControllerProvider.notifier).activeConversation;
  if (peerId == null) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(tx(en: 'Open a conversation first.', pt: 'Abra uma conversa primeiro.', es: 'Abre una conversación primero.')),
        backgroundColor: AppColors.neonRed,
      ),
    );
    return;
  }
  final count = ref.read(chatControllerProvider.notifier).importWhatsApp(peerId, chat);
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        tx(en: 'Imported $count messages from WhatsApp.', pt: 'Importadas $count mensagens do WhatsApp.', es: 'Importados $count mensajes de WhatsApp.'),
      ),
    ),
  );
}
