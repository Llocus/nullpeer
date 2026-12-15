import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/models/chat_message.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/widgets/attachments.dart';
import '../../groups/widgets/group_member.dart';
import '../../home/widgets/account_menus.dart';
import '../models/story.dart';
import '../providers/story_providers.dart';
import 'story_canvas.dart';
import 'story_style.dart';

Future<void> showStoryViewer(BuildContext context, {required List<String> authors, required String start}) => showDialog<void>(
  context: context,
  barrierColor: Colors.black87,
  builder: (_) => StoryViewer(authors: authors, start: start),
);

class StoryViewer extends ConsumerStatefulWidget {
  const StoryViewer({super.key, required this.authors, required this.start});

  final List<String> authors;
  final String start;

  static AnimationController clock(TickerProvider vsync) => AnimationController(vsync: vsync, animationBehavior: AnimationBehavior.preserve);

  static Duration imageDuration(String caption) => Duration(milliseconds: (8000 + caption.trim().length * 60).clamp(8000, 15000));

  static Duration textDuration(String text) => Duration(milliseconds: (4000 + text.length * 50).clamp(5000, 12000));

  @override
  ConsumerState<StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends ConsumerState<StoryViewer> with TickerProviderStateMixin {
  late int _author = widget.authors.indexOf(widget.start).clamp(0, widget.authors.length - 1);
  int _index = 0;
  bool _held = false;
  bool _muted = false;
  bool _fullscreen = false;
  bool _ready = false;
  bool _video = false;
  final _progress = ValueNotifier<double>(0);
  final _reply = TextEditingController();
  final _replyFocus = FocusNode();
  late final AnimationController _timer = StoryViewer.clock(this)
    ..addListener(() => _progress.value = _timer.value)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) _next();
    });
  late final AnimationController _heart = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  String get _userId => ref.read(authControllerProvider).session?.userId ?? '';

  String get _authorId => widget.authors[_author];

  bool get _mine => _authorId == _userId;

  bool get _paused => _held || _replyFocus.hasFocus || _reply.text.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _replyFocus.addListener(_syncPause);
    _reply.addListener(_syncPause);
    final stories = _stories(ref.read(storyControllerProvider));
    if (!_mine) {
      final seen = ref.read(storyControllerProvider).seen;
      final first = stories.indexWhere((story) => !seen.contains(story.id));
      if (first > 0) _index = first;
    }
  }

  @override
  void dispose() {
    _timer.dispose();
    _heart.dispose();
    _progress.dispose();
    _reply.dispose();
    _replyFocus.dispose();
    super.dispose();
  }

  List<Story> _stories(StoryState state) => _authorId == _userId ? state.mine : state.others[_authorId] ?? const [];

  void _syncPause() {
    if (!mounted) return;
    setState(() {});
    if (_paused) {
      _timer.stop();
    } else if (_ready && !_video) {
      unawaited(_timer.forward());
    }
  }

  void _onReady(Story story, Duration? duration) {
    if (!mounted || _ready) return;
    _ready = true;
    _video = story.kind == StoryKind.video && duration != null;
    if (!_mine) unawaited(ref.read(storyControllerProvider.notifier).view(story));
    if (_video) {
      setState(() {});
      return;
    }
    _timer.duration = story.kind == StoryKind.text ? StoryViewer.textDuration(story.text) : StoryViewer.imageDuration(story.text);
    _timer.forward(from: 0);
    if (_paused) _timer.stop();
    setState(() {});
  }

  void _show(int author, int index) {
    _timer.stop();
    _timer.value = 0;
    _progress.value = 0;
    setState(() {
      _author = author;
      _index = index;
      _ready = false;
      _video = false;
      _reply.clear();
    });
  }

  void _next() {
    final stories = _stories(ref.read(storyControllerProvider));
    if (_index + 1 < stories.length) {
      _show(_author, _index + 1);
    } else if (_author + 1 < widget.authors.length) {
      final nextStories = _storiesOf(_author + 1);
      final seen = ref.read(storyControllerProvider).seen;
      final first = nextStories.indexWhere((story) => !seen.contains(story.id));
      _show(_author + 1, first < 0 ? 0 : first);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  List<Story> _storiesOf(int author) {
    final state = ref.read(storyControllerProvider);
    final id = widget.authors[author];
    return id == _userId ? state.mine : state.others[id] ?? const [];
  }

  void _previous() {
    if (_index > 0) {
      _show(_author, _index - 1);
    } else if (_author > 0) {
      _show(_author - 1, (_storiesOf(_author - 1).length - 1).clamp(0, 999));
    } else {
      _show(_author, 0);
    }
  }

  Future<void> _like(Story story) async {
    final liked = !ref.read(storyControllerProvider).liked.contains(story.id);
    if (liked) unawaited(_heart.forward(from: 0));
    await ref.read(storyControllerProvider.notifier).like(story, liked);
  }

  Future<void> _sendReply(Story story) async {
    final text = _reply.text.trim();
    if (text.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    _reply.clear();
    _replyFocus.unfocus();
    final label = switch (story.kind) {
      StoryKind.text => 'Status · ${story.text}',
      StoryKind.image => 'Status · 📷 ${story.text}'.trim(),
      StoryKind.video => 'Status · 🎬 ${story.text}'.trim(),
    };
    final snippet = label.length > ReplyReference.maxSnippet ? label.substring(0, ReplyReference.maxSnippet) : label;
    await ref
        .read(chatControllerProvider.notifier)
        .send(
          story.author,
          text,
          replyTo: ReplyReference(messageId: story.id, senderId: story.author, snippet: snippet),
        );
    messenger.showSnackBar(
      SnackBar(
        content: Text(tx(en: 'Reply sent', pt: 'Resposta enviada', es: 'Respuesta enviada')),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _delete(Story story) async {
    _held = true;
    _syncPause();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        title: Text(tx(en: 'Delete story?', pt: 'Apagar story?', es: '¿Eliminar historia?')),
        content: Text(
          tx(
            en: 'Are you sure you want to delete this story? This cannot be undone.',
            pt: 'Tem certeza de que deseja apagar este story? Esta ação não pode ser desfeita.',
            es: '¿Seguro que quieres eliminar esta historia? Esta acción no se puede deshacer.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('story_delete_confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.neonRed, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tx(en: 'Delete', pt: 'Apagar', es: 'Eliminar')),
          ),
        ],
      ),
    );
    _held = false;
    if (confirmed != true || !mounted) {
      _syncPause();
      return;
    }
    final remaining = ref.read(storyControllerProvider).mine.length - 1;
    await ref.read(storyControllerProvider.notifier).delete(story.id);
    if (!mounted) return;
    if (remaining <= 0) {
      Navigator.of(context).pop();
    } else {
      _show(_author, _index.clamp(0, remaining - 1));
    }
  }

  Future<void> _viewers(Story story) async {
    _held = true;
    _syncPause();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfaceElevated,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => _ViewersSheet(storyId: story.id),
    );
    _held = false;
    _syncPause();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _replyFocus.hasFocus) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight:
        _next();
      case LogicalKeyboardKey.arrowLeft:
        _previous();
      case LogicalKeyboardKey.space:
        _held = !_held;
        _syncPause();
      case LogicalKeyboardKey.keyF:
        setState(() => _fullscreen = !_fullscreen);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _bars(int count) => ValueListenableBuilder<double>(
    valueListenable: _progress,
    builder: (context, fill, _) => Row(
      children: [
        for (var index = 0; index < count; index++)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _show(_author, index),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    height: 3,
                    child: LinearProgressIndicator(
                      value: index < _index ? 1 : (index == _index ? fill : 0),
                      backgroundColor: Colors.white24,
                      color: AppColors.neonCyan,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(storyControllerProvider);
    final stories = _stories(state);
    final size = MediaQuery.sizeOf(context);
    final mobile = size.width < 600;
    final whole = _fullscreen || mobile;
    final height = whole ? size.height : (size.height - 24).clamp(560.0, 1400.0);
    final width = whole ? size.width : (height * 9 / 16).clamp(360.0, size.width * 0.85);
    final radius = whole ? BorderRadius.zero : BorderRadius.circular(16);
    if (stories.isEmpty) {
      return Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          width: 360,
          height: 220,
          decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(16)),
          alignment: Alignment.center,
          child: Text(
            tx(en: 'This story is no longer available.', pt: 'Este story não está mais disponível.', es: 'Esta historia ya no está disponible.'),
            style: const TextStyle(color: Colors.white70),
          ),
        ),
      );
    }
    final index = _index.clamp(0, stories.length - 1);
    final story = stories[index];
    final author = ref.watch(groupMemberProvider(_authorId));
    final name = _mine ? tx(en: 'My status', pt: 'Meu Status', es: 'Mi estado') : author.name;
    final liked = state.liked.contains(story.id);
    final caption = story.kind == StoryKind.text ? '' : story.text;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: whole ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Focus(
        autofocus: true,
        onKeyEvent: _key,
        child: GestureDetector(
          onLongPressStart: (_) {
            _held = true;
            _syncPause();
          },
          onLongPressEnd: (_) {
            _held = false;
            _syncPause();
          },
          child: Container(
            key: const ValueKey('story_viewer'),
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: radius,
              boxShadow: whole ? null : [BoxShadow(color: AppColors.neonCyan.withValues(alpha: 0.2), blurRadius: 20, spreadRadius: 2)],
            ),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: StoryCanvas(
                      key: ValueKey('canvas_${story.id}'),
                      story: story,
                      paused: _paused,
                      muted: _muted,
                      onReady: (duration) => _onReady(story, duration),
                      onProgress: (value) => _progress.value = value,
                      onFinished: _next,
                    ),
                  ),
                  Positioned.fill(
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            key: const ValueKey('story_previous'),
                            behavior: HitTestBehavior.translucent,
                            onTap: () => _replyFocus.hasFocus ? _replyFocus.unfocus() : _previous(),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: GestureDetector(
                            key: const ValueKey('story_next'),
                            behavior: HitTestBehavior.translucent,
                            onTap: () => _replyFocus.hasFocus ? _replyFocus.unfocus() : _next(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IgnorePointer(
                    child: Center(
                      child: AnimatedBuilder(
                        animation: _heart,
                        builder: (context, _) {
                          if (_heart.isDismissed || _heart.isCompleted) return const SizedBox.shrink();
                          final value = Curves.easeOutBack.transform(_heart.value.clamp(0, 1));
                          return Opacity(
                            opacity: (1 - _heart.value).clamp(0, 1),
                            child: Transform.scale(
                              scale: 0.5 + value,
                              child: Icon(Icons.favorite, size: 96, color: AppColors.neonCyan),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Positioned(top: 12, left: 12, right: 12, child: _bars(stories.length)),
                  Positioned(
                    top: 24,
                    left: 14,
                    right: 8,
                    child: Row(
                      children: [
                        AppAvatar(photo: author.photo, name: _mine ? ref.watch(ownIdentityProvider).name : author.name, radius: 16),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                StoryStyle.age(story.date),
                                style: TextStyle(color: AppColors.neonCyan, fontSize: 10, fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                        if (_paused)
                          const Padding(
                            padding: EdgeInsets.only(right: 4),
                            child: Icon(Icons.pause_rounded, color: Colors.white70, size: 18),
                          ),
                        if (story.kind == StoryKind.video)
                          IconButton(
                            key: const ValueKey('story_mute'),
                            icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: _muted ? AppColors.neonRed : Colors.white, size: 20),
                            tooltip: _muted ? tx(en: 'Unmute', pt: 'Ativar som', es: 'Activar sonido') : tx(en: 'Mute', pt: 'Silenciar', es: 'Silenciar'),
                            onPressed: () => setState(() => _muted = !_muted),
                          ),
                        if (story.attachment case final attachment?)
                          IconButton(
                            key: const ValueKey('story_save'),
                            icon: const Icon(Icons.download_rounded, color: Colors.white, size: 20),
                            tooltip: story.kind == StoryKind.video
                                ? tx(en: 'Save video to device', pt: 'Salvar vídeo no dispositivo', es: 'Guardar video en el dispositivo')
                                : tx(en: 'Save photo to device', pt: 'Salvar foto no dispositivo', es: 'Guardar foto en el dispositivo'),
                            onPressed: () => saveAttachment(context, ref, attachment, holders: [story.author]),
                          ),
                        if (!mobile)
                          IconButton(
                            key: const ValueKey('story_fullscreen'),
                            icon: Icon(
                              _fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                              color: _fullscreen ? AppColors.neonCyan : Colors.white,
                              size: 22,
                            ),
                            tooltip: _fullscreen
                                ? tx(en: 'Exit full screen (F)', pt: 'Sair da tela cheia (F)', es: 'Salir de pantalla completa (F)')
                                : tx(en: 'Full screen (F)', pt: 'Tela cheia (F)', es: 'Pantalla completa (F)'),
                            onPressed: () => setState(() => _fullscreen = !_fullscreen),
                          ),
                        if (_mine)
                          IconButton(
                            key: const ValueKey('story_delete'),
                            icon: const Icon(Icons.delete_outline, color: AppColors.neonRed, size: 20),
                            tooltip: tx(en: 'Delete this story', pt: 'Apagar este story', es: 'Eliminar esta historia'),
                            onPressed: () => _delete(story),
                          ),
                        IconButton(
                          key: const ValueKey('story_close'),
                          icon: const Icon(Icons.close, color: Colors.white70, size: 22),
                          tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                  if (caption.isNotEmpty)
                    Positioned(
                      bottom: _mine ? 52 : 72,
                      left: 16,
                      right: 16,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Text(
                            caption,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ),
                    ),
                  if (_mine)
                    Positioned(
                      bottom: 12,
                      left: 16,
                      child: InkWell(
                        key: const ValueKey('story_views'),
                        onTap: () => _viewers(story),
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.75),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white24, width: 0.8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.remove_red_eye_outlined, color: AppColors.neonCyan, size: 15),
                              const SizedBox(width: 6),
                              Text(
                                story.viewers.length == 1
                                    ? tx(en: '1 view', pt: '1 visualização', es: '1 visualización')
                                    : tx(
                                        en: '${story.viewers.length} views',
                                        pt: '${story.viewers.length} visualizações',
                                        es: '${story.viewers.length} visualizaciones',
                                      ),
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                              if (story.likes > 0) ...[
                                const SizedBox(width: 8),
                                Container(width: 1, height: 12, color: Colors.white24),
                                const SizedBox(width: 8),
                                Icon(Icons.favorite, color: AppColors.neonCyan, size: 14),
                                const SizedBox(width: 4),
                                Text(
                                  '${story.likes}',
                                  style: TextStyle(color: AppColors.neonCyan, fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    Positioned(
                      bottom: 12,
                      left: 12,
                      right: 12,
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey('story_reply'),
                              controller: _reply,
                              focusNode: _replyFocus,
                              maxLength: 1000,
                              style: const TextStyle(color: Colors.white, fontSize: 14),
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _sendReply(story),
                              decoration: InputDecoration(
                                counterText: '',
                                hintText: tx(en: 'Reply to $name...', pt: 'Responder a $name...', es: 'Responder a $name...'),
                                hintStyle: const TextStyle(color: Colors.white54, fontSize: 13),
                                filled: true,
                                fillColor: Colors.black.withValues(alpha: 0.6),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: const BorderSide(color: Colors.white24),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: const BorderSide(color: Colors.white24),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide(color: AppColors.neonCyan),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (_reply.text.trim().isNotEmpty)
                            IconButton(
                              key: const ValueKey('story_reply_send'),
                              icon: Icon(Icons.send_rounded, color: AppColors.neonCyan),
                              tooltip: tx(en: 'Send', pt: 'Enviar', es: 'Enviar'),
                              onPressed: () => _sendReply(story),
                            )
                          else
                            IconButton(
                              key: const ValueKey('story_like'),
                              icon: Icon(liked ? Icons.favorite : Icons.favorite_border, color: liked ? AppColors.neonCyan : Colors.white),
                              tooltip: tx(en: 'Like', pt: 'Curtir', es: 'Me gusta'),
                              onPressed: () => _like(story),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewersSheet extends ConsumerWidget {
  const _ViewersSheet({required this.storyId});

  final String storyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final story = ref.watch(storyControllerProvider.select((state) => state.mine.where((story) => story.id == storyId).firstOrNull));
    final viewers = (story?.viewers.entries.toList() ?? [])..sort((a, b) => b.value.at.compareTo(a.value.at));
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tx(en: 'Viewed by (${viewers.length})', pt: 'Visualizado por (${viewers.length})', es: 'Visto por (${viewers.length})'),
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (viewers.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    tx(en: 'Nobody has viewed this story yet.', pt: 'Ninguém visualizou este story ainda.', es: 'Nadie ha visto esta historia todavía.'),
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final entry in viewers)
                      Consumer(
                        builder: (context, ref, _) {
                          final member = ref.watch(groupMemberProvider(entry.key));
                          return ListTile(
                            key: ValueKey('story_viewer_${entry.key}'),
                            contentPadding: EdgeInsets.zero,
                            leading: AppAvatar(photo: member.photo, name: member.name, radius: 18),
                            title: Text(member.name, style: const TextStyle(color: Colors.white)),
                            subtitle: Text(
                              StoryStyle.age(DateTime.fromMillisecondsSinceEpoch(entry.value.at)),
                              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                            ),
                            trailing: entry.value.liked ? Icon(Icons.favorite, color: AppColors.neonCyan, size: 18) : null,
                          );
                        },
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
