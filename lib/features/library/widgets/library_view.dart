import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../chat/models/attachment.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/utils/chat_time.dart';
import '../../chat/widgets/attachments.dart';
import '../../home/home_navigation.dart';
import '../../stories/widgets/story_canvas.dart';
import '../models/library_item.dart';
import '../providers/library_providers.dart';
import 'media_icon.dart';

class LibraryView extends ConsumerStatefulWidget {
  const LibraryView({super.key, this.showHeader = true});

  final bool showHeader;

  @override
  ConsumerState<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends ConsumerState<LibraryView> {
  final _search = TextEditingController();
  bool _grid = true;
  LibraryFilter _filter = const LibraryFilter();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _conversationName(String conversation) {
    final chat = ref.read(chatControllerProvider);
    final group = chat.groups[conversation];
    if (group != null) return group.name;
    return ref.read(contactProvider(conversation))?.name ?? tx(en: 'Saved messages', pt: 'Mensagens Salvas', es: 'Mensajes guardados');
  }

  void _setFilter(LibraryFilter filter) => setState(() => _filter = filter);

  Future<void> _open(LibraryItem item) async {
    final attachment = item.attachment;
    final holders = [item.message.senderId, item.conversation, ...ref.read(chatControllerProvider).groups[item.conversation]?.members ?? const <String>[]];
    switch (item.kind) {
      case MediaKind.image:
        try {
          final bytes = await ref.read(mediaServiceProvider).download(attachment, holders: holders);
          if (mounted) await showImageViewer(context, attachment, bytes);
        } on Exception catch (error) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mediaError(error))));
        }
      case MediaKind.video:
        await showDialog<void>(
          context: context,
          builder: (_) => _VideoDialog(attachment: attachment, holders: holders),
        );
      case MediaKind.audio || MediaKind.document || MediaKind.other:
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => Dialog(
            backgroundColor: AppColors.surface,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: BlobHolders(
                ids: holders,
                child: AttachmentView(attachment: attachment, mine: false),
              ),
            ),
          ),
        );
    }
    ref.invalidate(storedBlobsProvider);
  }

  Future<void> _actions(LibraryItem item) async {
    final media = ref.read(mediaServiceProvider);
    final permanent = await media.isPermanent(item.attachment);
    if (!mounted) return;
    final holders = [item.message.senderId, item.conversation];
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surfaceElevated,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                '${formatBytes(item.attachment.size)} · ${_conversationName(item.conversation)} · ${ChatTime.dateHeader(item.message.date)}',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            ),
            const Divider(color: AppColors.border, height: 1),
            for (final (key, icon, label) in [
              (
                'open',
                Icons.open_in_full_rounded,
                switch (item.kind) {
                  MediaKind.image => tx(en: 'View', pt: 'Ver', es: 'Ver'),
                  MediaKind.video => tx(en: 'Watch', pt: 'Assistir', es: 'Ver'),
                  MediaKind.audio => tx(en: 'Listen', pt: 'Ouvir', es: 'Escuchar'),
                  _ => tx(en: 'Open', pt: 'Abrir', es: 'Abrir'),
                },
              ),
              ('organize', Icons.label_outline_rounded, tx(en: 'Organize', pt: 'Organizar', es: 'Organizar')),
              ('save', Icons.save_alt_rounded, tx(en: 'Save as…', pt: 'Salvar como…', es: 'Guardar como…')),
              (
                'keep',
                permanent ? Icons.push_pin : Icons.push_pin_outlined,
                permanent
                    ? tx(en: 'Stop keeping forever', pt: 'Deixar de manter para sempre', es: 'Dejar de conservar para siempre')
                    : tx(en: 'Keep media forever', pt: 'Manter mídia para sempre', es: 'Conservar para siempre'),
              ),
              ('chat', Icons.chat_bubble_outline_rounded, tx(en: 'Go to the chat', pt: 'Ir para a conversa', es: 'Ir al chat')),
              if (item.stored)
                ('delete', Icons.delete_outline_rounded, tx(en: 'Remove from this device', pt: 'Apagar deste aparelho', es: 'Borrar de este dispositivo')),
            ])
              ListTile(
                key: ValueKey('library_action_$key'),
                leading: Icon(icon, color: key == 'delete' ? AppColors.neonRed : AppColors.neonCyan),
                title: Text(label, style: TextStyle(color: key == 'delete' ? AppColors.neonRed : Colors.white)),
                onTap: () => Navigator.pop(sheetContext, key),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'open':
        await _open(item);
      case 'organize':
        await _organize(item);
      case 'save':
        await saveAttachment(context, ref, item.attachment, holders: holders);
        ref.invalidate(storedBlobsProvider);
      case 'keep':
        await media.setPermanent(item.attachment, !permanent, holders: holders);
        ref.invalidate(storedBlobsProvider);
      case 'chat':
        ref.read(chatNavigationProvider.notifier).open(item.conversation);
      case 'delete':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            backgroundColor: AppColors.surfaceElevated,
            title: Text(tx(en: 'Remove from this device?', pt: 'Apagar deste aparelho?', es: '¿Borrar de este dispositivo?')),
            content: Text(
              tx(
                en: 'The message stays in the chat. The file can be downloaded again while whoever sent it still has it.',
                pt: 'A mensagem continua na conversa. O arquivo pode ser baixado de novo enquanto quem enviou ainda o tiver.',
                es: 'El mensaje sigue en el chat. El archivo puede descargarse de nuevo mientras quien lo envió aún lo tenga.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
              ),
              FilledButton(
                key: const ValueKey('library_delete_confirm'),
                style: FilledButton.styleFrom(backgroundColor: AppColors.neonRed, foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(tx(en: 'Remove', pt: 'Apagar', es: 'Borrar')),
              ),
            ],
          ),
        );
        if (confirmed == true) await ref.read(downloadsProvider.notifier).forget(item.attachment);
    }
  }

  Future<void> _organize(LibraryItem item) async {
    final name = TextEditingController(text: item.notes.name);
    final description = TextEditingController(text: item.notes.description);
    final category = TextEditingController(text: item.notes.category);
    final tags = TextEditingController(text: item.notes.tags.join(', '));
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        title: Text(tx(en: 'Organize', pt: 'Organizar', es: 'Organizar')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tx(
                  en: 'Only on this device. Nobody else sees this.',
                  pt: 'Só neste aparelho. Ninguém mais vê isto.',
                  es: 'Solo en este dispositivo. Nadie más lo ve.',
                ),
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
              TextField(
                key: const ValueKey('library_name'),
                controller: name,
                maxLength: MediaNotes.maxName,
                decoration: InputDecoration(
                  labelText: tx(en: 'Name', pt: 'Nome', es: 'Nombre'),
                  hintText: item.attachment.name,
                ),
              ),
              TextField(
                key: const ValueKey('library_description'),
                controller: description,
                maxLength: MediaNotes.maxDescription,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(
                  labelText: tx(en: 'Description', pt: 'Descrição', es: 'Descripción'),
                ),
              ),
              TextField(
                key: const ValueKey('library_category'),
                controller: category,
                maxLength: MediaNotes.maxCategory,
                decoration: InputDecoration(
                  labelText: tx(en: 'Category', pt: 'Categoria', es: 'Categoría'),
                ),
              ),
              TextField(
                key: const ValueKey('library_tags'),
                controller: tags,
                decoration: InputDecoration(
                  labelText: tx(en: 'Tags (comma separated)', pt: 'Etiquetas (separadas por vírgula)', es: 'Etiquetas (separadas por comas)'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (!item.notes.empty)
            TextButton(
              key: const ValueKey('library_restore'),
              onPressed: () {
                name.clear();
                description.clear();
                category.clear();
                tags.clear();
                Navigator.pop(dialogContext, true);
              },
              child: Text(tx(en: 'Restore', pt: 'Restaurar', es: 'Restaurar')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('library_save'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
          ),
        ],
      ),
    );
    if (saved == true) {
      await ref
          .read(libraryNotesProvider.notifier)
          .save(item.attachment.blobId, MediaNotes.of(name: name.text, description: description.text, category: category.text, tags: tags.text.split(',')));
    }
    for (final controller in [name, description, category, tags]) {
      controller.dispose();
    }
  }

  Widget _thumbnail(LibraryItem item, double size) {
    if (item.kind == MediaKind.image && item.stored) {
      return Consumer(
        builder: (context, ref, _) {
          final bytes = ref.watch(attachmentBytesProvider(BlobRequest(item.attachment, const [])));
          final preview = item.attachment.previewBytes;
          final image = bytes.value ?? preview;
          return image == null
              ? MediaIcon(kind: item.kind, size: size)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(image, width: size, height: size, fit: BoxFit.cover, cacheWidth: 300, gaplessPlayback: true),
                );
        },
      );
    }
    final preview = item.kind == MediaKind.image ? item.attachment.previewBytes : null;
    if (preview != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.memory(preview, width: size, height: size, fit: BoxFit.cover),
      );
    }
    return MediaIcon(kind: item.kind, size: size);
  }

  @override
  Widget build(BuildContext context) {
    final filter = _filter;
    final all = ref.watch(libraryItemsProvider);
    final items = filter.apply(all, _conversationName);
    final categories = {for (final item in all) item.notes.category}..remove('');
    final tags = {for (final item in all) ...item.notes.tags};
    final storedBytes = all.where((item) => item.stored).fold<int>(0, (sum, item) => sum + item.attachment.size);
    return Container(
      color: AppColors.mainBackground,
      child: Column(
        children: [
          if (widget.showHeader)
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: [
                  const Icon(Icons.perm_media_rounded, color: AppColors.neonCyan),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tx(en: 'Media', pt: 'Mídias', es: 'Medios'),
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  Text(
                    tx(
                      en: '${formatBytes(storedBytes)} on this device',
                      pt: '${formatBytes(storedBytes)} neste aparelho',
                      es: '${formatBytes(storedBytes)} en este dispositivo',
                    ),
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                  const OpenMediaFolderButton(),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: TextField(
              key: const ValueKey('library_search'),
              controller: _search,
              onChanged: (value) => _setFilter(filter.copyWith(query: value)),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search, color: AppColors.textMuted),
                hintText: tx(
                  en: 'Search by name, description, tag or chat...',
                  pt: 'Buscar por nome, descrição, etiqueta ou conversa...',
                  es: 'Buscar por nombre, descripción, etiqueta o chat...',
                ),
                isDense: true,
                suffixIcon: filter.query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: tx(en: 'Clear', pt: 'Limpar', es: 'Limpiar'),
                        icon: const Icon(Icons.close, color: AppColors.textMuted),
                        onPressed: () {
                          _search.clear();
                          _setFilter(filter.copyWith(query: ''));
                        },
                      ),
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    key: const ValueKey('library_kind_all'),
                    label: Text(tx(en: 'All', pt: 'Tudo', es: 'Todo')),
                    selected: filter.kind == null,
                    onSelected: (_) => _setFilter(filter.copyWith(clearKind: true)),
                  ),
                ),
                for (final kind in MediaKind.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      key: ValueKey('library_kind_${kind.name}'),
                      label: Text(mediaKindLabel(kind)),
                      selected: filter.kind == kind,
                      onSelected: (_) => _setFilter(filter.copyWith(kind: kind)),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                FilterChip(
                  key: const ValueKey('library_stored'),
                  label: Text(tx(en: 'On this device', pt: 'Neste aparelho', es: 'En este dispositivo')),
                  selected: filter.storedOnly,
                  onSelected: (value) => _setFilter(filter.copyWith(storedOnly: value)),
                ),
                if (categories.isNotEmpty)
                  DropdownButton<String?>(
                    value: filter.category,
                    hint: Text(tx(en: 'Category', pt: 'Categoria', es: 'Categoría')),
                    dropdownColor: AppColors.surfaceElevated,
                    items: [
                      DropdownMenuItem<String?>(
                        child: Text(tx(en: 'All categories', pt: 'Todas as categorias', es: 'Todas las categorías')),
                      ),
                      for (final category in categories.toList()..sort()) DropdownMenuItem(value: category, child: Text(category)),
                    ],
                    onChanged: (value) => _setFilter(value == null ? filter.copyWith(clearCategory: true) : filter.copyWith(category: value)),
                  ),
                if (tags.isNotEmpty)
                  DropdownButton<String?>(
                    value: filter.tag,
                    hint: Text(tx(en: 'Tag', pt: 'Etiqueta', es: 'Etiqueta')),
                    dropdownColor: AppColors.surfaceElevated,
                    items: [
                      DropdownMenuItem<String?>(
                        child: Text(tx(en: 'All tags', pt: 'Todas as etiquetas', es: 'Todas las etiquetas')),
                      ),
                      for (final tag in tags.toList()..sort()) DropdownMenuItem(value: tag, child: Text('#$tag')),
                    ],
                    onChanged: (value) => _setFilter(value == null ? filter.copyWith(clearTag: true) : filter.copyWith(tag: value)),
                  ),
                DropdownButton<LibraryOrder>(
                  key: const ValueKey('library_order'),
                  value: filter.order,
                  dropdownColor: AppColors.surfaceElevated,
                  items: [
                    DropdownMenuItem(
                      value: LibraryOrder.newest,
                      child: Text(tx(en: 'Newest', pt: 'Mais recentes', es: 'Más recientes')),
                    ),
                    DropdownMenuItem(
                      value: LibraryOrder.name,
                      child: Text(tx(en: 'Name', pt: 'Nome', es: 'Nombre')),
                    ),
                    DropdownMenuItem(
                      value: LibraryOrder.size,
                      child: Text(tx(en: 'Size', pt: 'Tamanho', es: 'Tamaño')),
                    ),
                  ],
                  onChanged: (value) => _setFilter(filter.copyWith(order: value)),
                ),
                IconButton(
                  tooltip: filter.ascending
                      ? tx(en: 'Ascending', pt: 'Crescente', es: 'Ascendente')
                      : tx(en: 'Descending', pt: 'Decrescente', es: 'Descendente'),
                  icon: Icon(filter.ascending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, color: AppColors.textMuted, size: 18),
                  onPressed: () => _setFilter(filter.copyWith(ascending: !filter.ascending)),
                ),
                IconButton(
                  key: const ValueKey('library_layout'),
                  tooltip: _grid ? tx(en: 'List', pt: 'Lista', es: 'Lista') : tx(en: 'Grid', pt: 'Grade', es: 'Cuadrícula'),
                  icon: Icon(_grid ? Icons.view_list_rounded : Icons.grid_view_rounded, color: AppColors.textMuted, size: 20),
                  onPressed: () => setState(() => _grid = !_grid),
                ),
              ],
            ),
          ),
          const Divider(color: AppColors.border, height: 1),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.perm_media_outlined, size: 56, color: AppColors.textMuted),
                          const SizedBox(height: 12),
                          Text(
                            filter.narrowed
                                ? tx(en: 'Nothing matches these filters', pt: 'Nada corresponde a esses filtros', es: 'Nada coincide con estos filtros')
                                : tx(en: 'No media yet', pt: 'Nenhuma mídia ainda', es: 'Aún no hay medios'),
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          if (filter.narrowed)
                            TextButton(
                              onPressed: () {
                                _search.clear();
                                _setFilter(LibraryFilter(order: filter.order, ascending: filter.ascending, storedOnly: filter.storedOnly));
                              },
                              child: Text(tx(en: 'Clear filters', pt: 'Limpar filtros', es: 'Limpiar filtros')),
                            ),
                        ],
                      ),
                    ),
                  )
                : _grid
                ? GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 150,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.8,
                    ),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return InkWell(
                        key: ValueKey('library_item_${item.attachment.blobId}'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _actions(item),
                        child: Column(
                          children: [
                            Expanded(
                              child: LayoutBuilder(
                                builder: (context, constraints) => Stack(
                                  children: [
                                    Center(child: _thumbnail(item, constraints.maxWidth)),
                                    if (!item.stored)
                                      const Positioned(right: 4, top: 4, child: Icon(Icons.cloud_download_outlined, size: 16, color: Colors.white70)),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 12),
                            ),
                            Text(formatBytes(item.attachment.size), style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                          ],
                        ),
                      );
                    },
                  )
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return ListTile(
                        key: ValueKey('library_item_${item.attachment.blobId}'),
                        onTap: () => _actions(item),
                        leading: _thumbnail(item, 44),
                        title: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white),
                        ),
                        subtitle: Text(
                          [
                            formatBytes(item.attachment.size),
                            _conversationName(item.conversation),
                            ChatTime.dateHeader(item.message.date),
                            if (item.notes.category.isNotEmpty) item.notes.category,
                            ...item.notes.tags.map((tag) => '#$tag'),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                        ),
                        trailing: item.stored ? null : const Icon(Icons.cloud_download_outlined, color: AppColors.textMuted, size: 18),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _VideoDialog extends ConsumerStatefulWidget {
  const _VideoDialog({required this.attachment, required this.holders});

  final Attachment attachment;
  final List<String> holders;

  @override
  ConsumerState<_VideoDialog> createState() => _VideoDialogState();
}

class _VideoDialogState extends ConsumerState<_VideoDialog> {
  bool _paused = false;

  @override
  Widget build(BuildContext context) {
    final bytes = ref.watch(attachmentBytesProvider(BlobRequest(widget.attachment, widget.holders)));
    return Dialog(
      backgroundColor: Colors.black,
      insetPadding: const EdgeInsets.all(12),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            switch (bytes) {
              AsyncData(:final value) => GestureDetector(
                onTap: () => setState(() => _paused = !_paused),
                child: StoryVideo(bytes: value, attachment: widget.attachment, paused: _paused),
              ),
              AsyncError(:final error) => Center(
                child: Text(mediaError(error), style: const TextStyle(color: Colors.white70)),
              ),
              _ => const Center(child: CircularProgressIndicator(color: AppColors.neonCyan)),
            },
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
