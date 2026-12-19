import 'dart:async';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_client.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../providers/expression_providers.dart';
import '../services/emoji_kitchen.dart';
import '../services/gif_service.dart';
import '../services/folder_stickers.dart';
import '../services/sticker_library.dart';
import '../services/whatsapp_mirror.dart';
import '../services/sticker_pack.dart';
import 'attachments.dart';
import 'builtin_stickers.dart';
import 'expressive_messages.dart';
import 'sticker_editor_dialog.dart';
import 'video_sticker_dialog.dart';

enum ExpressiveTab { emoji, gif, sticker }

sealed class StickerPick {
  const StickerPick();
}

class BuiltinPick extends StickerPick {
  const BuiltinPick(this.id);

  final String id;
}

class SavedPick extends StickerPick {
  const SavedPick(this.sticker);

  final SavedSticker sticker;
}

class KitchenPick extends StickerPick {
  const KitchenPick(this.mix);

  final KitchenMix mix;
}

class ExpressivePanel extends ConsumerStatefulWidget {
  const ExpressivePanel({super.key, required this.onEmoji, this.onBackspace, this.onGif, this.onSticker, this.height = 340});

  final ValueChanged<String> onEmoji;
  final VoidCallback? onBackspace;
  final ValueChanged<GifResult>? onGif;
  final ValueChanged<StickerPick>? onSticker;
  final double height;

  @override
  ConsumerState<ExpressivePanel> createState() => _ExpressivePanelState();
}

bool get expressivePanelOnPhone => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

class _ExpressivePanelState extends ConsumerState<ExpressivePanel> {
  late ExpressiveTab _tab = _initialTab();

  ExpressiveTab _initialTab() {
    if (expressivePanelOnPhone) return ExpressiveTab.sticker;
    try {
      final saved = ref.read(appPreferencesProvider).expressiveTab(_userId);
      return ExpressiveTab.values.firstWhere((tab) => tab.name == saved, orElse: () => ExpressiveTab.emoji);
    } on Object {
      return ExpressiveTab.emoji;
    }
  }

  String get _userId => ref.read(authControllerProvider).session?.userId ?? '';

  void _select(ExpressiveTab tab) {
    setState(() => _tab = tab);
    if (expressivePanelOnPhone) return;
    try {
      unawaited(ref.read(appPreferencesProvider).setExpressiveTab(_userId, tab.name));
    } on Object {
      return;
    }
  }

  static const _tabHeight = 44.0;

  @override
  Widget build(BuildContext context) {
    final tab = switch (_tab) {
      ExpressiveTab.gif when widget.onGif == null => ExpressiveTab.emoji,
      ExpressiveTab.sticker when widget.onSticker == null => ExpressiveTab.emoji,
      final other => other,
    };
    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _tabs(tab),
          Expanded(
            child: switch (tab) {
              ExpressiveTab.emoji => _emojiPicker(),
              ExpressiveTab.gif => _GifPicker(onPick: widget.onGif!),
              ExpressiveTab.sticker => _StickerPicker(onPick: widget.onSticker!),
            },
          ),
        ],
      ),
    );
  }

  Widget _tabs(ExpressiveTab current) => Container(
    height: _tabHeight,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border(bottom: BorderSide(color: AppColors.ink(0.1))),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _tabButton(current, ExpressiveTab.emoji, 'Emojis', Icons.sentiment_satisfied_alt_outlined, Icons.sentiment_satisfied_alt),
        if (widget.onGif != null) ...[const SizedBox(width: 8), _tabButton(current, ExpressiveTab.gif, 'GIFs', Icons.gif_box_outlined, Icons.gif_box)],
        if (widget.onSticker != null) ...[
          const SizedBox(width: 8),
          _tabButton(current, ExpressiveTab.sticker, tx(en: 'Stickers', pt: 'Figurinhas', es: 'Stickers'), Icons.sticky_note_2_outlined, Icons.sticky_note_2),
        ],
      ],
    ),
  );

  Widget _tabButton(ExpressiveTab current, ExpressiveTab tab, String label, IconData icon, IconData activeIcon) {
    final selected = current == tab;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: ValueKey('expressive_tab_${tab.name}'),
        onTap: () => _select(tab),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? AppColors.neonCyan.withValues(alpha: 0.15) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border: selected ? Border.all(color: AppColors.neonCyan.withValues(alpha: 0.5)) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(selected ? activeIcon : icon, size: 18, color: selected ? AppColors.neonCyan : AppColors.ink(0.6)),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: selected ? AppColors.neonCyan : AppColors.ink(0.6),
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emojiPicker() => EmojiPicker(
    onEmojiSelected: (_, emoji) => widget.onEmoji(emoji.emoji),
    onBackspacePressed: widget.onBackspace,
    config: Config(
      height: widget.height - _tabHeight,
      checkPlatformCompatibility: true,
      emojiViewConfig: EmojiViewConfig(backgroundColor: AppColors.background, noRecents: const EmojiNoRecents(), columns: 9),
      categoryViewConfig: CategoryViewConfig(
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.neonCyan,
        iconColorSelected: AppColors.neonCyan,
        iconColor: AppColors.ink(0.54),
      ),
      bottomActionBarConfig: BottomActionBarConfig(backgroundColor: AppColors.surface, buttonColor: AppColors.surface, buttonIconColor: AppColors.ink(0.54)),
      searchViewConfig: SearchViewConfig(backgroundColor: AppColors.background, buttonIconColor: AppColors.neonCyan),
    ),
  );
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.hint, required this.onChanged, this.trailing});

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
    child: Row(
      children: [
        Expanded(
          child: Container(
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.ink(0.12)),
            ),
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
              cursorColor: AppColors.neonCyan,
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(color: AppColors.ink(0.38), fontSize: 13),
                prefixIcon: Icon(Icons.search, size: 18, color: AppColors.ink(0.54)),
                suffixIcon: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => controller.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                          tooltip: tx(en: 'Clear', pt: 'Limpar', es: 'Borrar'),
                          icon: Icon(Icons.close, size: 16, color: AppColors.ink(0.54)),
                          onPressed: () {
                            controller.clear();
                            onChanged('');
                          },
                        ),
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                isDense: true,
              ),
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.selected, required this.onTap, this.outlined = false});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool outlined;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: outlined ? (selected ? AppColors.neonCyan.withValues(alpha: 0.2) : Colors.transparent) : (selected ? AppColors.neonCyan : AppColors.surface),
          borderRadius: BorderRadius.circular(14),
          border: outlined ? Border.all(color: selected ? AppColors.neonCyan : AppColors.ink(0.1), width: selected ? 1.2 : 1) : null,
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: outlined ? (selected ? AppColors.neonCyan : AppColors.ink(0.7)) : (selected ? Colors.black : AppColors.ink(0.7)),
              fontSize: 11,
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ),
    ),
  );
}

class _GifPicker extends ConsumerStatefulWidget {
  const _GifPicker({required this.onPick});

  final ValueChanged<GifResult> onPick;

  @override
  ConsumerState<_GifPicker> createState() => _GifPickerState();
}

class _GifPickerState extends ConsumerState<_GifPicker> {
  final _search = TextEditingController();
  Timer? _debounce;
  String? _category = '';
  List<GifResult> _gifs = const [];
  bool _loading = true;
  String? _error;
  int _request = 0;

  List<(String, String)> get _categories => [
    ('', tx(en: '🔥 Trending', pt: '🔥 Em alta', es: '🔥 Tendencias')),
    ('laugh', tx(en: '😂 Laughs', pt: '😂 Risos', es: '😂 Risas')),
    ('love', tx(en: '❤️ Love', pt: '❤️ Amor', es: '❤️ Amor')),
    ('ghost', tx(en: '👻 Ghost', pt: '👻 Fantasma', es: '👻 Fantasma')),
    ('applause', tx(en: '👏 Applause', pt: '👏 Palmas', es: '👏 Aplausos')),
    ('party', tx(en: '🎉 Party', pt: '🎉 Festa', es: '🎉 Fiesta')),
    ('crying', tx(en: '😭 Crying', pt: '😭 Choro', es: '😭 Llanto')),
    ('shocked', tx(en: '😮 Shocked', pt: '😮 Chocado', es: '😮 Sorprendido')),
    ('cats', tx(en: '🐱 Cats', pt: '🐱 Gatos', es: '🐱 Gatos')),
    ('dance', tx(en: '💃 Dance', pt: '💃 Dança', es: '💃 Baile')),
    ('thumbs up', tx(en: '👍 Cool', pt: '👍 Legal', es: '👍 Genial')),
  ];

  @override
  void initState() {
    super.initState();
    _load('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load(String query) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final language = _category == null ? I18n.instance.current : null;
      final gifs = await ref.read(gifServiceProvider).search(query, language: language);
      if (!mounted || request != _request) return;
      setState(() {
        _gifs = gifs;
        _loading = false;
      });
    } on Exception catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _gifs = const [];
        _loading = false;
        _error = error is ApiException && error.errorCode == 'ERR_GIFS_UNAVAILABLE'
            ? tx(en: 'GIFs are unavailable right now.', pt: 'GIFs indisponíveis no momento.', es: 'Los GIF no están disponibles ahora.')
            : mediaError(error);
      });
    }
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      setState(() => _category = value.trim().isEmpty ? '' : null);
      _load(value.trim());
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _SearchField(
        controller: _search,
        hint: tx(en: 'Search GIFs on GIPHY...', pt: 'Buscar GIFs no GIPHY...', es: 'Buscar GIFs en GIPHY...'),
        onChanged: _onSearch,
        trailing: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black45,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.ink(0.1)),
            ),
            child: Text(
              'GIPHY',
              style: TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.w900, fontSize: 10, letterSpacing: 1.0),
            ),
          ),
        ),
      ),
      SizedBox(
        height: 34,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          scrollDirection: Axis.horizontal,
          itemCount: _categories.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, index) {
            final (query, label) = _categories[index];
            return _Pill(
              label: label,
              selected: _category == query,
              onTap: () {
                _debounce?.cancel();
                _search.clear();
                setState(() => _category = query);
                _load(query);
              },
            );
          },
        ),
      ),
      const SizedBox(height: 4),
      Expanded(child: _grid()),
    ],
  );

  Widget _grid() {
    if (_loading) return Center(child: CircularProgressIndicator(color: AppColors.neonCyan));
    if (_error != null || _gifs.isEmpty) {
      return Center(
        child: Text(
          _error ?? tx(en: 'No GIF found.', pt: 'Nenhum GIF encontrado.', es: 'No se encontró ningún GIF.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.ink(0.38), fontSize: 13),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 8, mainAxisSpacing: 8, childAspectRatio: 1.35),
      itemCount: _gifs.length,
      itemBuilder: (context, index) => _GifTile(gif: _gifs[index], onTap: () => widget.onPick(_gifs[index])),
    );
  }
}

class _GifTile extends ConsumerStatefulWidget {
  const _GifTile({required this.gif, required this.onTap});

  final GifResult gif;
  final VoidCallback onTap;

  @override
  ConsumerState<_GifTile> createState() => _GifTileState();
}

class _GifTileState extends ConsumerState<_GifTile> {
  late Future<Uint8List> _preview = ref.read(gifServiceProvider).preview(widget.gif);

  @override
  void didUpdateWidget(_GifTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gif.id != widget.gif.id) _preview = ref.read(gifServiceProvider).preview(widget.gif);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.gif.title.isEmpty ? 'GIF' : widget.gif.title,
    button: true,
    child: InkWell(
      key: ValueKey('gif_${widget.gif.id}'),
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.ink(0.1)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FutureBuilder(
              future: _preview,
              builder: (context, snapshot) => switch (snapshot) {
                AsyncSnapshot(:final data?) => Image.memory(data, fit: BoxFit.cover, gaplessPlayback: true),
                AsyncSnapshot(hasError: true) => Center(child: Icon(Icons.broken_image, color: AppColors.ink(0.24), size: 28)),
                _ => Center(
                  child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neonCyan)),
                ),
              },
            ),
            const Positioned(bottom: 6, left: 6, child: GifBadge()),
          ],
        ),
      ),
    ),
  );
}

class _StickerPicker extends ConsumerStatefulWidget {
  const _StickerPicker({required this.onPick});

  final ValueChanged<StickerPick> onPick;

  @override
  ConsumerState<_StickerPicker> createState() => _StickerPickerState();
}

class _StickerPickerState extends ConsumerState<_StickerPicker> {
  final _search = TextEditingController();
  String _query = '';
  String _pack = _custom;
  bool _creating = false;

  static const _custom = 'custom';
  static const _whatsapp = 'whatsapp';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final video = await videoStickersAvailable();
    if (!mounted) return;
    final source = video ? await _chooseSource() : 'images';
    if (source == null || !mounted) return;
    if (source == 'video') return _fromVideo();
    final files = await openFiles(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'stickers',
          extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'wastickers', 'zip'],
          mimeTypes: ['image/png', 'image/jpeg', 'image/webp', 'image/gif', 'application/zip', 'application/octet-stream'],
          uniformTypeIdentifiers: ['public.image', 'public.zip-archive', 'public.data'],
        ),
      ],
    );
    if (files.isEmpty || !mounted) return;
    if (files.length == 1 && !StickerPack.isPack(files.single.name)) return _createOne(await files.single.readAsBytes());
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _creating = true);
    try {
      final items = <Uint8List>[];
      var title = '';
      for (final file in files) {
        final bytes = await file.readAsBytes();
        if (StickerPack.isPack(file.name)) {
          final pack = await StickerPack.read(bytes);
          items.addAll(pack.stickers);
          if (title.isEmpty) title = pack.title;
        } else {
          items.add(bytes);
        }
      }
      final result = await ref.read(savedStickersProvider.notifier).createMany(items, words: title);
      messenger.showSnackBar(SnackBar(content: Text(importSummary(result))));
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(stickerError(error)), backgroundColor: AppColors.neonRed));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<String?> _chooseSource() => showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      key: const ValueKey('sticker_source'),
      backgroundColor: AppColors.surface,
      title: Text(tx(en: 'New sticker', pt: 'Nova figurinha', es: 'Nuevo sticker')),
      children: [
        SimpleDialogOption(
          key: const ValueKey('sticker_source_images'),
          onPressed: () => Navigator.pop(dialogContext, 'images'),
          child: ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(tx(en: 'Images or sticker pack', pt: 'Imagens ou pacote de figurinhas', es: 'Imágenes o paquete de stickers')),
            subtitle: Text(tx(en: 'PNG, WebP, GIF, .wastickers or .zip', pt: 'PNG, WebP, GIF, .wastickers ou .zip', es: 'PNG, WebP, GIF, .wastickers o .zip')),
          ),
        ),
        SimpleDialogOption(
          key: const ValueKey('sticker_source_video'),
          onPressed: () => Navigator.pop(dialogContext, 'video'),
          child: ListTile(
            leading: const Icon(Icons.movie_creation_outlined),
            title: Text(tx(en: 'Part of a video', pt: 'Trecho de um vídeo', es: 'Parte de un video')),
            subtitle: Text(tx(en: 'Becomes an animated sticker', pt: 'Vira uma figurinha animada', es: 'Se convierte en un sticker animado')),
          ),
        ),
      ],
    ),
  );

  Future<void> _fromVideo() async {
    final bytes = await showVideoStickerDialog(context);
    if (bytes == null || !mounted) return;
    await _save(bytes);
  }

  Future<void> _createOne(Uint8List rawBytes) async {
    if (!mounted) return;
    final editedBytes = await showStickerEditorDialog(context, imageBytes: rawBytes);
    if (editedBytes == null || !mounted) return;
    await _save(editedBytes);
  }

  Future<void> _save(Uint8List bytes) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _creating = true);
    try {
      if (bytes.length > StickerLibrary.maxSourceBytes) throw const StickerFailure('ERR_FILE_TOO_LARGE');
      final sticker = await ref.read(savedStickersProvider.notifier).create(bytes);
      if (!mounted) return;
      final words = await showStickerWords(context);
      if (words != null && words.isNotEmpty) await ref.read(savedStickersProvider.notifier).setWords(sticker.id, words);
      messenger.showSnackBar(
        SnackBar(
          content: Text(tx(en: 'Sticker created!', pt: 'Figurinha criada!', es: '¡Sticker creado!')),
        ),
      );
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(stickerError(error)), backgroundColor: AppColors.neonRed));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _manage(SavedSticker sticker) async {
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          tx(en: 'Delete sticker?', pt: 'Excluir figurinha?', es: '¿Eliminar sticker?'),
          style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
              style: const TextStyle(color: Colors.grey),
            ),
          ),
          TextButton(
            key: const ValueKey('sticker_words'),
            onPressed: () => Navigator.pop(dialogContext, 'words'),
            child: Text(tx(en: 'Words', pt: 'Palavras', es: 'Palabras')),
          ),
          FilledButton(
            key: const ValueKey('sticker_delete'),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: AppColors.textPrimary),
            onPressed: () => Navigator.pop(dialogContext, 'delete'),
            child: Text(tx(en: 'Delete', pt: 'Excluir', es: 'Eliminar')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    final stickers = ref.read(savedStickersProvider.notifier);
    if (action == 'delete') {
      await stickers.remove(sticker.id);
    } else if (action == 'words') {
      final words = await showStickerWords(context, initial: sticker.words);
      if (words != null) await stickers.setWords(sticker.id, words);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(savedStickersProvider).value ?? const <SavedSticker>[];
    final packs = builtinPacks;
    final query = _query.trim().toLowerCase();
    final Widget grid;
    if (query.isNotEmpty) {
      grid = _grid([
        for (final sticker in saved)
          if (sticker.words.toLowerCase().contains(query)) _savedCell(sticker),
        for (final pack in packs)
          for (final sticker in pack.stickers)
            if (sticker.name.toLowerCase().contains(query) || sticker.text.toLowerCase().contains(query) || sticker.emoji.contains(query))
              _builtinCell(sticker),
      ]);
    } else if (_pack == _custom) {
      grid = _grid([_createCell(), for (final sticker in saved) _savedCell(sticker)]);
    } else if (_pack == _whatsapp) {
      grid = _FolderStickerGrid(onPick: widget.onPick);
    } else {
      final pack = packs.where((pack) => pack.id == _pack).firstOrNull ?? packs.first;
      grid = _grid([for (final sticker in pack.stickers) _builtinCell(sticker)]);
    }
    return Column(
      children: [
        _SearchField(
          controller: _search,
          hint: tx(en: 'Search stickers by word...', pt: 'Buscar figurinha por palavra...', es: 'Buscar sticker por palabra...'),
          onChanged: (value) => setState(() => _query = value),
        ),
        Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          color: AppColors.surface,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final (id, label) in [
                (_custom, '⭐ ${tx(en: 'My stickers', pt: 'Minhas Figurinhas', es: 'Mis stickers')}'),
                if (FolderStickers.available) (_whatsapp, '💬 WhatsApp'),
                for (final pack in packs) (pack.id, '${pack.icon} ${pack.name}'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _Pill(label: label, selected: query.isEmpty && _pack == id, outlined: true, onTap: () => setState(() => _pack = id)),
                ),
            ],
          ),
        ),
        Expanded(child: grid),
      ],
    );
  }

  Widget _grid(List<Widget> cells) {
    if (cells.isEmpty) {
      return Center(
        child: Text(
          tx(en: 'No stickers found.', pt: 'Nenhuma figurinha encontrada.', es: 'No se encontraron stickers.'),
          style: TextStyle(color: AppColors.ink(0.38), fontSize: 13),
        ),
      );
    }
    return GridView.count(padding: const EdgeInsets.all(10), crossAxisCount: 4, crossAxisSpacing: 8, mainAxisSpacing: 8, children: cells);
  }

  Widget _cell({required Key key, required String label, required Widget child, required VoidCallback onTap, VoidCallback? onManage}) => Semantics(
    label: label,
    button: true,
    child: InkWell(
      key: key,
      onTap: onTap,
      onLongPress: onManage,
      onSecondaryTap: onManage,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppColors.textPrimary.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.ink(0.1)),
        ),
        child: Center(child: child),
      ),
    ),
  );

  Widget _builtinCell(BuiltinSticker sticker) => _cell(
    key: ValueKey('sticker_${sticker.id}'),
    label: sticker.name,
    onTap: () => widget.onPick(BuiltinPick(sticker.id)),
    child: FittedBox(child: BuiltinStickerArt(sticker: sticker, size: 68)),
  );

  Widget _savedCell(SavedSticker sticker) => _cell(
    key: ValueKey('saved_sticker_${sticker.id}'),
    label: sticker.words.isEmpty ? stickerLabel() : sticker.words,
    onTap: () => widget.onPick(SavedPick(sticker)),
    onManage: () => _manage(sticker),
    child: BlobHolders(
      ids: [?ref.read(authControllerProvider).session?.userId],
      child: BlobImage(attachment: sticker.attachment, width: 68, height: 68, fit: BoxFit.contain),
    ),
  );

  Widget _createCell() => Semantics(
    button: true,
    child: InkWell(
      key: const ValueKey('sticker_create'),
      onTap: _creating ? null : _create,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.ink(0.12)),
        ),
        child: _creating
            ? Center(
                child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neonCyan)),
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_rounded, size: 28, color: AppColors.ink(0.7)),
                  const SizedBox(height: 4),
                  Text(
                    tx(en: 'Create', pt: 'Criar', es: 'Crear'),
                    style: TextStyle(color: AppColors.ink(0.7), fontSize: 12, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
      ),
    ),
  );
}

class _FolderStickerGrid extends ConsumerStatefulWidget {
  const _FolderStickerGrid({required this.onPick});

  final ValueChanged<StickerPick> onPick;

  @override
  ConsumerState<_FolderStickerGrid> createState() => _FolderStickerGridState();
}

class _FolderStickerGridState extends ConsumerState<_FolderStickerGrid> {
  final Map<String, Future<Uint8List?>> _bytes = {};
  final Map<String, SavedSticker> _made = {};
  String? _working;

  Future<Uint8List?> _read(FolderSticker sticker) => _bytes.putIfAbsent(sticker.ref, () => ref.read(folderStickersProvider).read(sticker));

  Future<void> _pick(FolderSticker sticker) async {
    final made = _made[sticker.ref];
    if (made != null) return widget.onPick(SavedPick(made));
    if (_working != null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _working = sticker.ref);
    try {
      final bytes = await _read(sticker);
      if (bytes == null) throw const StickerFailure('ERR_STICKER_NOT_IMAGE');
      final saved = await ref.read(savedStickersProvider.notifier).create(bytes);
      _made[sticker.ref] = saved;
      widget.onPick(SavedPick(saved));
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(stickerError(error)), backgroundColor: AppColors.neonRed));
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final folder = ref.watch(stickerFolderProvider);
    if (folder.isLoading) return Center(child: CircularProgressIndicator(color: AppColors.neonCyan));
    if (folder.value == null) {
      final mirrored = ref.watch(mirroredStickersProvider).value ?? const <MirroredSticker>[];
      return mirrored.isEmpty ? _setup() : _mirrored(mirrored);
    }
    final list = ref.watch(folderStickerListProvider);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tx(
                    en: 'Tap a sticker to send it. It is also kept in My stickers.',
                    pt: 'Toque numa figurinha para enviar. Ela também fica em Minhas Figurinhas.',
                    es: 'Toca un sticker para enviarlo. También se guarda en Mis stickers.',
                  ),
                  style: TextStyle(color: AppColors.ink(0.5), fontSize: 11),
                ),
              ),
              IconButton(
                key: const ValueKey('folder_stickers_refresh'),
                tooltip: tx(en: 'Refresh', pt: 'Atualizar', es: 'Actualizar'),
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: () => ref.invalidate(folderStickerListProvider),
              ),
              IconButton(
                key: const ValueKey('folder_stickers_change'),
                tooltip: tx(en: 'Choose another folder', pt: 'Escolher outra pasta', es: 'Elegir otra carpeta'),
                icon: const Icon(Icons.folder_open_outlined, size: 18),
                onPressed: () => ref.read(stickerFolderProvider.notifier).choose(),
              ),
            ],
          ),
        ),
        Expanded(
          child: list.when(
            loading: () => Center(child: CircularProgressIndicator(color: AppColors.neonCyan)),
            error: (_, _) => _setup(),
            data: (stickers) => stickers.isEmpty
                ? Center(
                    child: Text(
                      tx(en: 'No stickers in this folder yet.', pt: 'Nenhuma figurinha nesta pasta ainda.', es: 'Todavía no hay stickers en esta carpeta.'),
                      style: TextStyle(color: AppColors.ink(0.38), fontSize: 13),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(10),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, crossAxisSpacing: 8, mainAxisSpacing: 8),
                    itemCount: stickers.length,
                    itemBuilder: (context, index) => _cell(stickers[index]),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _cell(FolderSticker sticker) => InkWell(
    key: ValueKey('folder_sticker_${sticker.name}'),
    onTap: () => _pick(sticker),
    borderRadius: BorderRadius.circular(10),
    child: Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.textPrimary.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.ink(0.1)),
      ),
      child: _working == sticker.ref
          ? Center(
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neonCyan)),
            )
          : FutureBuilder<Uint8List?>(
              future: _read(sticker),
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes == null) return const SizedBox.shrink();
                return Image.memory(bytes, fit: BoxFit.contain, cacheWidth: 160, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink());
              },
            ),
    ),
  );

  Future<void> _pickMirrored(MirroredSticker sticker) async {
    final made = _made[sticker.key];
    if (made != null) return widget.onPick(SavedPick(made));
    if (_working != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final userId = ref.read(authControllerProvider).session?.userId;
    setState(() => _working = sticker.key);
    try {
      final saved = await ref.read(savedStickersProvider.notifier).save(sticker.attachment, [?userId]);
      _made[sticker.key] = saved;
      widget.onPick(SavedPick(saved));
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(stickerError(error)), backgroundColor: AppColors.neonRed));
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  Widget _mirrored(List<MirroredSticker> stickers) {
    final userId = ref.read(authControllerProvider).session?.userId;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tx(
                    en: 'From the WhatsApp folder on your other device.',
                    pt: 'Da pasta do WhatsApp do seu outro aparelho.',
                    es: 'De la carpeta de WhatsApp de tu otro dispositivo.',
                  ),
                  style: TextStyle(color: AppColors.ink(0.5), fontSize: 11),
                ),
              ),
              IconButton(
                key: const ValueKey('folder_stickers_change'),
                tooltip: tx(en: 'Choose a folder on this device', pt: 'Escolher uma pasta neste aparelho', es: 'Elegir una carpeta en este dispositivo'),
                icon: const Icon(Icons.folder_open_outlined, size: 18),
                onPressed: () => ref.read(stickerFolderProvider.notifier).choose(),
              ),
            ],
          ),
        ),
        Expanded(
          child: BlobHolders(
            ids: [?userId],
            child: GridView.builder(
              padding: const EdgeInsets.all(10),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, crossAxisSpacing: 8, mainAxisSpacing: 8),
              itemCount: stickers.length,
              itemBuilder: (context, index) {
                final sticker = stickers[index];
                return InkWell(
                  key: ValueKey('mirrored_sticker_${sticker.key}'),
                  onTap: () => _pickMirrored(sticker),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppColors.textPrimary.withValues(alpha: 0.03),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.ink(0.1)),
                    ),
                    child: _working == sticker.key
                        ? Center(
                            child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neonCyan)),
                          )
                        : BlobImage(attachment: sticker.attachment, width: 68, height: 68, fit: BoxFit.contain),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _setup() {
    final android = Theme.of(context).platform == TargetPlatform.android;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.chat_bubble_outline, size: 36, color: AppColors.ink(0.4)),
            const SizedBox(height: 10),
            Text(
              android
                  ? tx(
                      en: 'Show the stickers you have on WhatsApp. Allow access to the WhatsApp Stickers folder once and they show up here.',
                      pt: 'Mostre aqui as figurinhas que você tem no WhatsApp. Permita o acesso à pasta WhatsApp Stickers uma vez e elas aparecem aqui.',
                      es: 'Muestra aquí los stickers que tienes en WhatsApp. Permite el acceso a la carpeta WhatsApp Stickers una vez y aparecerán aquí.',
                    )
                  : tx(
                      en: 'Choose a folder with stickers, for example a copy of the WhatsApp Stickers folder from your phone.',
                      pt: 'Escolha uma pasta com figurinhas, por exemplo uma cópia da pasta WhatsApp Stickers do seu celular.',
                      es: 'Elige una carpeta con stickers, por ejemplo una copia de la carpeta WhatsApp Stickers de tu teléfono.',
                    ),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.ink(0.6), fontSize: 13),
            ),
            if (android) ...[
              const SizedBox(height: 6),
              Text(
                'Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Stickers',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.ink(0.4), fontSize: 11),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const ValueKey('folder_stickers_choose'),
              onPressed: () => ref.read(stickerFolderProvider.notifier).choose(),
              icon: const Icon(Icons.folder_open_outlined),
              label: Text(
                android
                    ? tx(en: 'Allow WhatsApp folder', pt: 'Permitir pasta do WhatsApp', es: 'Permitir carpeta de WhatsApp')
                    : tx(en: 'Choose folder', pt: 'Escolher pasta', es: 'Elegir carpeta'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String stickerError(Object error) => switch (error) {
  StickerFailure(code: 'ERR_STICKER_LIMIT') => tx(
    en: 'You reached the limit of ${StickerLibrary.maxStickers} stickers.',
    pt: 'Você chegou ao limite de ${StickerLibrary.maxStickers} figurinhas.',
    es: 'Llegaste al límite de ${StickerLibrary.maxStickers} stickers.',
  ),
  StickerFailure(code: 'ERR_STICKER_PACK') => tx(
    en: 'No stickers were found in this pack.',
    pt: 'Nenhuma figurinha foi encontrada neste pacote.',
    es: 'No se encontraron stickers en este paquete.',
  ),
  StickerFailure(code: 'ERR_FILE_TOO_LARGE') => tx(en: 'The image is too large.', pt: 'A imagem é grande demais.', es: 'La imagen es demasiado grande.'),
  StickerFailure() => tx(
    en: 'This file is not a supported image.',
    pt: 'Este arquivo não é uma imagem compatível.',
    es: 'Este archivo no es una imagen compatible.',
  ),
  _ => mediaError(error),
};

Future<String?> showStickerWords(BuildContext context, {String initial = ''}) => showDialog<String>(
  context: context,
  builder: (_) => _StickerWordsDialog(initial: initial),
);

class _StickerWordsDialog extends StatefulWidget {
  const _StickerWordsDialog({required this.initial});

  final String initial;

  @override
  State<_StickerWordsDialog> createState() => _StickerWordsDialogState();
}

class _StickerWordsDialogState extends State<_StickerWordsDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: AppColors.surface,
    title: Text(
      tx(en: 'Sticker words', pt: 'Palavras da figurinha', es: 'Palabras del sticker'),
      style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
    ),
    content: TextField(
      key: const ValueKey('sticker_words_field'),
      controller: _controller,
      autofocus: true,
      maxLength: SavedSticker.maxWords,
      style: TextStyle(color: AppColors.textPrimary),
      decoration: InputDecoration(
        hintText: tx(en: 'E.g. good morning, hi', pt: 'Ex.: bom dia, oi, saudação', es: 'Ej.: buenos días, hola'),
        helperText: tx(en: 'Used when searching stickers.', pt: 'Usadas na busca de figurinhas.', es: 'Se usan al buscar stickers.'),
      ),
      onSubmitted: (value) => Navigator.pop(context, value.trim()),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
      ),
      FilledButton(
        key: const ValueKey('sticker_words_save'),
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
      ),
    ],
  );
}

class EmojiNoRecents extends StatelessWidget {
  const EmojiNoRecents({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      tx(en: 'No recent emojis yet', pt: 'Nenhum emoji recente ainda', es: 'Aún no hay emojis recientes'),
      style: TextStyle(color: AppColors.textMuted, fontSize: 14),
    ),
  );
}

String importSummary(({int added, int failed, bool full}) result) {
  final added = tx(
    en: result.added == 1 ? '1 sticker added.' : '${result.added} stickers added.',
    pt: result.added == 1 ? '1 figurinha adicionada.' : '${result.added} figurinhas adicionadas.',
    es: result.added == 1 ? '1 sticker añadido.' : '${result.added} stickers añadidos.',
  );
  if (result.full) {
    return '$added ${tx(en: 'The limit of ${StickerLibrary.maxStickers} stickers was reached.', pt: 'O limite de ${StickerLibrary.maxStickers} figurinhas foi atingido.', es: 'Se alcanzó el límite de ${StickerLibrary.maxStickers} stickers.')}';
  }
  if (result.failed == 0) return added;
  return '$added ${tx(en: '${result.failed} could not be read.', pt: '${result.failed} não puderam ser lidas.', es: '${result.failed} no se pudieron leer.')}';
}
