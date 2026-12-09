import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/services/media_service.dart';
import '../../chat/widgets/attachments.dart';
import '../../chat/widgets/voice_note.dart';
import '../../library/models/library_item.dart';
import '../../library/widgets/media_icon.dart';
import '../models/server.dart';
import '../protocol/server_state.dart';
import '../providers/servers_providers.dart';
import '../services/server_node.dart';

Future<MediaNotes?> showMediaNotesDialog(BuildContext context, {MediaNotes initial = const MediaNotes(), String fileName = '', int count = 1}) async {
  final name = TextEditingController(text: initial.name);
  final description = TextEditingController(text: initial.description);
  final category = TextEditingController(text: initial.category);
  final tags = TextEditingController(text: initial.tags.join(', '));
  final saved = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const ValueKey('media_notes_dialog'),
      backgroundColor: AppColors.dialogBackground,
      title: Text(
        count > 1 ? tx(en: '$count files', pt: '$count arquivos', es: '$count archivos') : tx(en: 'Media details', pt: 'Dados da mídia', es: 'Datos del medio'),
      ),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (count == 1)
                TextField(
                  key: const ValueKey('media_name'),
                  controller: name,
                  maxLength: MediaNotes.maxName,
                  decoration: InputDecoration(
                    labelText: tx(en: 'Name', pt: 'Nome', es: 'Nombre'),
                    hintText: fileName,
                  ),
                ),
              TextField(
                key: const ValueKey('media_description'),
                controller: description,
                maxLength: MediaNotes.maxDescription,
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: tx(en: 'Description', pt: 'Descrição', es: 'Descripción'),
                ),
              ),
              TextField(
                key: const ValueKey('media_category'),
                controller: category,
                maxLength: MediaNotes.maxCategory,
                decoration: InputDecoration(
                  labelText: tx(en: 'Category', pt: 'Categoria', es: 'Categoría'),
                ),
              ),
              TextField(
                key: const ValueKey('media_tags'),
                controller: tags,
                decoration: InputDecoration(
                  labelText: tx(en: 'Tags (comma separated)', pt: 'Etiquetas (separadas por vírgula)', es: 'Etiquetas (separadas por comas)'),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        FilledButton(
          key: const ValueKey('media_notes_save'),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
        ),
      ],
    ),
  );
  final result = saved == true ? MediaNotes.of(name: name.text, description: description.text, category: category.text, tags: tags.text.split(',')) : null;
  for (final controller in [name, description, category, tags]) {
    controller.dispose();
  }
  return result;
}

String mediaDetails(ServerMessage item) {
  final attachment = item.attachment!;
  final kind = mediaKindOf(attachment);
  return [
    mediaKindLabel(kind, plural: false),
    formatBytes(attachment.size),
    if (attachment.durationMs > 0) formatClock(Duration(milliseconds: attachment.durationMs)),
    if (item.notes.category.isNotEmpty) item.notes.category,
  ].join(' · ');
}

String mediaName(ServerMessage item) => item.notes.name.isNotEmpty ? item.notes.name : item.attachment!.name;

class MediaChannelView extends ConsumerStatefulWidget {
  const MediaChannelView({super.key, required this.serverId, required this.channelId});

  final String serverId;
  final String channelId;

  @override
  ConsumerState<MediaChannelView> createState() => _MediaChannelViewState();
}

class _MediaChannelViewState extends ConsumerState<MediaChannelView> {
  final _search = TextEditingController();
  MediaKind? _kind;
  String? _category;
  String? _tag;
  bool _grid = false;
  bool _busy = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ServerMessage> _filtered(List<ServerMessage> items) {
    final words = normalizeSearch(_search.text).split(' ').where((word) => word.isNotEmpty).toList();
    return [
      for (final item in items)
        if ((_kind == null || mediaKindOf(item.attachment!) == _kind) &&
            (_category == null || item.notes.category == _category) &&
            (_tag == null || item.notes.tags.contains(_tag)) &&
            words.every(
              (word) =>
                  normalizeSearch([mediaName(item), item.attachment!.name, item.notes.description, item.notes.category, ...item.notes.tags].join(' '))
                      .contains(word),
            ))
          item,
    ];
  }

  void _notify(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  String get _failed => tx(en: 'Could not do that now.', pt: 'Não foi possível agora.', es: 'No se pudo ahora.');

  Future<void> _upload(ServerNode node) async {
    final List<PreparedFile> files;
    try {
      files = await pickAttachments(context, AttachmentSource.document);
    } on Exception catch (error) {
      if (mounted) _notify(mediaError(error));
      return;
    }
    if (files.isEmpty || !mounted) return;
    final notes = await showMediaNotesDialog(context, fileName: files.first.name, count: files.length);
    if (notes == null || !mounted) return;
    setState(() => _busy = true);
    final media = ref.read(mediaServiceProvider);
    var added = 0;
    try {
      for (final file in files) {
        final attachment = await media.upload(file);
        if (await node.addMedia(widget.channelId, attachment, notes) != null) added++;
      }
    } on Exception catch (error) {
      if (mounted) _notify(mediaError(error));
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (added < files.length) _notify(_failed);
  }

  Future<void> _pull(ServerNode node) async {
    final picked = await showDialog<List<ServerMessage>>(
      context: context,
      builder: (_) => _PullDialog(node: node),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() => _busy = true);
    var added = 0;
    for (final message in picked) {
      final notes = MediaNotes.of(description: message.text ?? '');
      if (await node.addMedia(widget.channelId, message.attachment!, notes) != null) added++;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (added < picked.length) _notify(_failed);
  }

  Future<void> _edit(ServerNode node, ServerMessage item) async {
    final notes = await showMediaNotesDialog(context, initial: item.notes, fileName: item.attachment!.name);
    if (notes == null) return;
    if (await node.editMedia(widget.channelId, item.id, notes) == null && mounted) _notify(_failed);
  }

  Future<void> _remove(ServerNode node, ServerMessage item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.dialogBackground,
        title: Text(tx(en: 'Remove “${mediaName(item)}”?', pt: 'Remover “${mediaName(item)}”?', es: '¿Quitar “${mediaName(item)}”?')),
        content: Text(tx(en: 'It leaves the library for everyone.', pt: 'Ela sai da biblioteca para todos.', es: 'Sale de la biblioteca para todos.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('media_remove_confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.neonRed),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tx(en: 'Remove', pt: 'Remover', es: 'Quitar')),
          ),
        ],
      ),
    );
    if (confirmed == true) await node.delete(widget.channelId, item.id);
  }

  Future<void> _open(ServerNode node, ServerMessage item) => showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: AppColors.dialogBackground,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      mediaName(item),
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                    icon: const Icon(Icons.close, color: AppColors.textMuted),
                    onPressed: () => Navigator.pop(dialogContext),
                  ),
                ],
              ),
              Text(mediaDetails(item), style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
              const SizedBox(height: 12),
              BlobHolders(
                ids: node.holdersFor(item.author),
                child: AttachmentView(attachment: item.attachment!, mine: item.author == node.myId),
              ),
              if (item.notes.description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(item.notes.description, style: const TextStyle(color: Color(0xFFDCDDDE))),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Widget _menu(ServerNode node, ServerMessage item) => PopupMenuButton<String>(
    key: ValueKey('media_menu_${item.id}'),
    tooltip: tx(en: 'More', pt: 'Mais', es: 'Más'),
    icon: const Icon(Icons.more_vert, color: AppColors.textMuted),
    onSelected: (value) => value == 'edit' ? _edit(node, item) : _remove(node, item),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: 'edit',
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.edit_outlined),
          title: Text(tx(en: 'Edit', pt: 'Editar', es: 'Editar')),
        ),
      ),
      PopupMenuItem(
        value: 'remove',
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.delete_outline, color: AppColors.neonRed),
          title: Text(
            tx(en: 'Remove', pt: 'Remover', es: 'Quitar'),
            style: const TextStyle(color: AppColors.neonRed),
          ),
        ),
      ),
    ],
  );

  Widget _thumbnail(ServerMessage item, double size) {
    final preview = item.attachment!.previewBytes;
    if (preview == null) return MediaIcon(kind: mediaKindOf(item.attachment!), size: size);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.memory(preview, width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true),
    );
  }

  Widget _card(ServerNode node, ServerMessage item, bool manage) => Card(
    key: ValueKey('media_item_${item.id}'),
    color: AppColors.surfaceElevated,
    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _open(node, item),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _thumbnail(item, 56),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mediaName(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(mediaDetails(item), style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                  if (item.notes.description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        item.notes.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFDCDDDE), fontSize: 13),
                      ),
                    ),
                  if (item.notes.tags.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final tag in item.notes.tags)
                            ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: Text('#$tag', style: const TextStyle(fontSize: 12)),
                              onPressed: () => setState(() => _tag = tag),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (manage) _menu(node, item),
          ],
        ),
      ),
    ),
  );

  Widget _tile(ServerNode node, ServerMessage item, bool manage) => Card(
    key: ValueKey('media_item_${item.id}'),
    color: AppColors.surfaceElevated,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => _open(node, item),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: Center(child: _thumbnail(item, 72))),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mediaName(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    Text(
                      mediaDetails(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (manage) Positioned(top: 0, right: 0, child: _menu(node, item)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final node = ref.watch(serverNodeProvider(widget.serverId));
    if (node == null) return const SizedBox.shrink();
    final manage = node.canManageMedia && node.canWrite(widget.channelId);
    final all = node.mediaItems(widget.channelId).reversed.toList();
    final items = _filtered(all);
    final categories = {for (final item in all) item.notes.category}..remove('');
    final kinds = {for (final item in all) mediaKindOf(item.attachment!)};
    Widget chip(String label, bool selected, VoidCallback onTap, {Key? key}) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        key: key,
        label: Text(label),
        selected: selected,
        selectedColor: AppColors.neonCyan.withValues(alpha: 0.25),
        onSelected: (_) => onTap(),
      ),
    );
    return ColoredBox(
      key: const ValueKey('media_channel'),
      color: AppColors.mainBackground,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('media_search'),
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 18),
                      hintText: tx(en: 'Search the library', pt: 'Pesquisar na biblioteca', es: 'Buscar en la biblioteca'),
                      filled: true,
                      fillColor: AppColors.searchField,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                      suffixIcon: _search.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => setState(_search.clear)),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('media_layout'),
                  tooltip: _grid ? tx(en: 'List', pt: 'Lista', es: 'Lista') : tx(en: 'Grid', pt: 'Grade', es: 'Cuadrícula'),
                  icon: Icon(_grid ? Icons.view_list_rounded : Icons.grid_view_rounded, color: AppColors.textMuted),
                  onPressed: () => setState(() => _grid = !_grid),
                ),
                if (manage)
                  _busy
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : PopupMenuButton<String>(
                          key: const ValueKey('media_add'),
                          tooltip: tx(en: 'Add media', pt: 'Adicionar mídia', es: 'Añadir medio'),
                          icon: const Icon(Icons.add_circle_outline, color: AppColors.neonCyan),
                          onSelected: (value) => value == 'device' ? _upload(node) : _pull(node),
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              key: const ValueKey('media_add_device'),
                              value: 'device',
                              child: ListTile(
                                dense: true,
                                leading: const Icon(Icons.upload_file),
                                title: Text(tx(en: 'Upload from this device…', pt: 'Enviar do aparelho…', es: 'Subir desde el dispositivo…')),
                              ),
                            ),
                            PopupMenuItem(
                              key: const ValueKey('media_add_channels'),
                              value: 'channels',
                              child: ListTile(
                                dense: true,
                                leading: const Icon(Icons.chat_bubble_outline),
                                title: Text(tx(en: 'Pull from text channels…', pt: 'Puxar dos canais de texto…', es: 'Traer de los canales de texto…')),
                              ),
                            ),
                          ],
                        ),
              ],
            ),
          ),
          if (all.isNotEmpty)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                children: [
                  chip(tx(en: 'All', pt: 'Tudo', es: 'Todo'), _kind == null, () => setState(() => _kind = null)),
                  for (final kind in MediaKind.values)
                    if (kinds.contains(kind))
                      chip(
                        mediaKindLabel(kind),
                        _kind == kind,
                        () => setState(() => _kind = _kind == kind ? null : kind),
                        key: ValueKey('media_kind_${kind.name}'),
                      ),
                  for (final category in categories)
                    chip(category, _category == category, () => setState(() => _category = _category == category ? null : category)),
                  if (_tag != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(label: Text('#$_tag'), onDeleted: () => setState(() => _tag = null)),
                    ),
                ],
              ),
            ),
          Expanded(
            child: all.isEmpty
                ? _empty(manage)
                : items.isEmpty
                ? Center(
                    child: Text(
                      tx(en: 'Nothing matches the search.', pt: 'Nada corresponde à pesquisa.', es: 'Nada coincide con la búsqueda.'),
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  )
                : _grid
                ? GridView.extent(
                    padding: const EdgeInsets.all(12),
                    maxCrossAxisExtent: 180,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.9,
                    children: [for (final item in items) _tile(node, item, manage)],
                  )
                : ListView(padding: const EdgeInsets.symmetric(vertical: 6), children: [for (final item in items) _card(node, item, manage)]),
          ),
        ],
      ),
    );
  }

  Widget _empty(bool manage) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.video_library_outlined, size: 56, color: AppColors.textSecondary),
          const SizedBox(height: 10),
          Text(
            tx(en: 'No media yet', pt: 'Nenhuma mídia ainda', es: 'Aún no hay medios'),
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            manage
                ? tx(
                    en: 'Add videos, music and files from this device or from the text channels.',
                    pt: 'Adicione vídeos, músicas e arquivos do aparelho ou dos canais de texto.',
                    es: 'Añade vídeos, música y archivos desde el dispositivo o los canales de texto.',
                  )
                : tx(
                    en: 'The owner and moderators organize this library.',
                    pt: 'O dono e a moderação organizam esta biblioteca.',
                    es: 'El dueño y la moderación organizan esta biblioteca.',
                  ),
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textMuted),
          ),
        ],
      ),
    ),
  );
}

class _PullDialog extends StatefulWidget {
  const _PullDialog({required this.node});

  final ServerNode node;

  @override
  State<_PullDialog> createState() => _PullDialogState();
}

class _PullDialogState extends State<_PullDialog> {
  final Set<String> _picked = {};

  @override
  Widget build(BuildContext context) {
    final files = [
      for (final (channel, message) in widget.node.files())
        if (channel.kind == ChannelKind.text) (channel, message),
    ];
    return AlertDialog(
      backgroundColor: AppColors.dialogBackground,
      title: Text(tx(en: 'Pull from text channels', pt: 'Puxar dos canais de texto', es: 'Traer de los canales de texto')),
      content: SizedBox(
        width: 420,
        height: 420,
        child: files.isEmpty
            ? Center(
                child: Text(
                  tx(
                    en: 'No files were sent in the text channels.',
                    pt: 'Nenhum arquivo foi enviado nos canais de texto.',
                    es: 'No se enviaron archivos en los canales de texto.',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textMuted),
                ),
              )
            : ListView(
                children: [
                  for (final (channel, message) in files)
                    CheckboxListTile(
                      key: ValueKey('media_pull_${message.id}'),
                      value: _picked.contains(message.id),
                      onChanged: (value) => setState(() => value == true ? _picked.add(message.id) : _picked.remove(message.id)),
                      secondary: MediaIcon(kind: mediaKindOf(message.attachment!), size: 36),
                      title: Text(message.attachment!.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('#${channel.name} · ${formatBytes(message.attachment!.size)}', style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        FilledButton(
          key: const ValueKey('media_pull_confirm'),
          onPressed: _picked.isEmpty
              ? null
              : () => Navigator.pop(context, [
                  for (final (_, message) in files)
                    if (_picked.contains(message.id)) message,
                ]),
          child: Text(tx(en: 'Add ${_picked.length}', pt: 'Adicionar ${_picked.length}', es: 'Añadir ${_picked.length}')),
        ),
      ],
    );
  }
}
