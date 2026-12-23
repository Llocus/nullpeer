import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cross_file/cross_file.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/api_client.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../stories/widgets/story_ring.dart';
import '../../../core/ui/app_avatar.dart';
import '../../../core/ui/header_actions.dart';
import '../../auth/providers/auth_providers.dart';
import '../../home/widgets/account_menus.dart';
import '../../saved_notes/saved_notes.dart';
import '../models/chat_message.dart';
import '../models/contact.dart';
import '../models/message_content.dart';
import '../models/photo_grouping.dart';
import '../providers/live_location.dart';
import '../providers/outgoing_media.dart';
import '../services/photo_shrink.dart';
import 'outgoing_media_bubble.dart';
import '../providers/chat_providers.dart';
import '../providers/expression_providers.dart';
import '../../settings/providers/appearance_provider.dart';
import '../services/gif_service.dart';
import '../services/media_service.dart';
import '../services/share_received.dart';
import '../services/video_probe.dart';
import '../../../core/files/file_io_stream.dart';
import '../utils/chat_time.dart';
import '../utils/message_search.dart';
import 'attachments.dart';
import '../../calls/models/call.dart';
import '../../calls/providers/call_providers.dart';
import '../../calls/widgets/active_call.dart';
import '../../calls/widgets/microphone_access.dart';
import 'chat_input.dart';
import '../../settings/widgets/themes_section.dart';
import 'chat_backdrop.dart';
import 'conversation_gallery.dart';
import 'desktop_drop_zone.dart';
import 'emoji_mix_bar.dart';
import 'expressive_messages.dart';
import 'expressive_panel.dart';
import 'forward_dialog.dart';
import 'friend_profile_dialog.dart';
import 'message_row.dart';
import 'rich_content.dart';
import 'view_once.dart';
import 'contact_settings_dialogs.dart';
import '../../security/widgets/ephemeral_settings_dialog.dart';
import '../../security/widgets/safety_number_dialog.dart';
import '../../groups/models/group_state.dart';
import '../../groups/widgets/group_header.dart';
import '../../groups/widgets/group_member.dart';
import '../../activities/widgets/activity_card.dart';
import '../../transcription/providers/transcription_providers.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../models/attachment.dart';
import '../../calls/providers/group_call_providers.dart';
import '../../calls/widgets/group_call.dart';

class ChatArea extends ConsumerStatefulWidget {
  const ChatArea({super.key, required this.peerId, this.onBack});

  final String peerId;
  final VoidCallback? onBack;

  static const desktopBreakpoint = 850.0;

  @override
  ConsumerState<ChatArea> createState() => _ChatAreaState();
}

class _ChatAreaState extends ConsumerState<ChatArea> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _items = ItemScrollController();
  final _positions = ItemPositionsListener.create();
  final Map<String, GlobalKey> _rowKeys = {};
  List<ChatMessage> _shown = const [];
  Map<int, PhotoGroup> _photoGroups = const {};
  Map<int, int> _stickerLeaders = const {};
  late final OutgoingMediaController _outgoing;
  bool _showResults = false;
  late final ChatController _chat = ref.read(chatControllerProvider.notifier);
  bool _searching = false;
  bool? _chatInCall;
  List<String> _hits = const [];
  int _hit = 0;

  late final bool _notes = widget.peerId == ref.read(authControllerProvider).session?.userId;
  late final bool _group = GroupState.isGroupId(widget.peerId);

  @override
  void initState() {
    super.initState();
    _outgoing = ref.read(outgoingMediaProvider.notifier);
    if (!_notes) _chat.openConversation(widget.peerId);
    PendingShare.instance.deliveries.addListener(_deliverShared);
    WidgetsBinding.instance.addPostFrameCallback((_) => _deliverShared());
  }

  @override
  void dispose() {
    PendingShare.instance.deliveries.removeListener(_deliverShared);
    if (!_notes) _chat.closeConversation(widget.peerId);
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _startSearch() {
    setState(() => _searching = true);
    _searchFocus.requestFocus();
  }

  void _closeSearch() => setState(() {
    _searching = false;
    _showResults = false;
    _searchController.clear();
    _hits = const [];
  });

  void _search(List<ChatMessage> messages, String query) {
    final lower = query.trim().toLowerCase();
    setState(() {
      _hits = lower.isEmpty
          ? const []
          : [
              for (final message in messages.reversed)
                if (searchSnippet(message, lower) != null) message.id,
            ];
      _hit = 0;
      _showResults = _hits.isNotEmpty || lower.isNotEmpty;
    });
    _reveal();
  }

  void _step(int delta) {
    if (_hits.isEmpty) return;
    setState(() {
      _hit = (_hit + delta) % _hits.length;
      _showResults = false;
    });
    _reveal();
  }

  void _pick(int index) {
    setState(() {
      _hit = index;
      _showResults = false;
    });
    _reveal();
  }

  bool _scrollTo(String messageId, {Duration duration = const Duration(milliseconds: 250)}) {
    final index = _shown.indexWhere((message) => message.id == messageId);
    if (index < 0 || !_items.isAttached) return false;
    final leader = _photoGroups[index]?.leader ?? _stickerLeaders[index] ?? index;
    final target = _shown.length - 1 - leader;
    final visible = _positions.itemPositions.value.any((position) => position.index == target);
    if (visible) {
      _items.scrollTo(index: target, alignment: 0.4, duration: duration, curve: Curves.easeInOutCubic);
    } else {
      _items.jumpTo(index: target, alignment: 0.4);
    }
    return true;
  }

  void _reveal() {
    if (_hits.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _hits.isNotEmpty) _scrollTo(_hits[_hit]);
    });
  }

  ChatMessage? _replyTo;
  ChatMessage? _editing;

  void _cancelComposer() => setState(() {
    _replyTo = null;
    _editing = null;
  });

  ReplyReference? _takeReply() {
    final reply = _replyTo;
    if (reply == null) return null;
    _replyTo = null;
    final snippet = reply.preview.replaceAll('\n', ' ');
    return ReplyReference(
      messageId: reply.id,
      senderId: reply.senderId,
      snippet: snippet.length > ReplyReference.maxSnippet ? snippet.substring(0, ReplyReference.maxSnippet) : snippet,
    );
  }

  Future<void> _send(String text, bool viewOnce) async {
    try {
      if (_notes) {
        await ref.read(savedNotesProvider.notifier).add(text);
        return;
      }
      final editing = _editing;
      if (editing != null) {
        setState(() => _editing = null);
        await _chat.edit(widget.peerId, editing.id, text);
        return;
      }
      final reply = _takeReply();
      if (mounted) setState(() {});
      await _chat.send(widget.peerId, text, replyTo: reply, viewOnce: viewOnce);
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(txError(error.errorCode))));
    }
  }

  Future<void> _deliverShared() async {
    if (!mounted) return;
    final items = PendingShare.instance.consumeFor(widget.peerId);
    if (items.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final files = <PreparedFile>[];
    var text = '';
    try {
      for (final item in items) {
        final path = item.path;
        if (path == null) {
          text = item.text ?? '';
          continue;
        }
        if (await getDiskFileLength(path) > Attachment.limit) throw const MediaException('ERR_FILE_TOO_LARGE');
        final file = await PreparedFile.preparePath(path, item.name);
        final details = file.isVideo ? await const VideoProbe().probe(path) : null;
        files.add(details == null ? file : file.withVideo(details));
      }
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
      return;
    }
    if (files.isNotEmpty) {
      await _sendFiles(files, text, false);
    } else if (text.isNotEmpty) {
      await _send(text, false);
    }
  }

  void _warm(XFile file, MediaQuality quality) => _outgoing.warm(file, quality: quality);

  void _keepWarm(Iterable<String> paths, MediaQuality quality) => _outgoing.keepWarm(paths, quality: quality);

  void _sendPicked(List<XFile> files, {required bool document, required String caption, required bool viewOnce, required MediaQuality quality}) {
    final reply = _takeReply();
    if (mounted) setState(() {});
    _outgoing.send(widget.peerId, files, document: document, caption: caption, replyTo: reply, viewOnce: viewOnce, quality: quality);
  }

  Future<void> _sendFiles(List<PreparedFile> files, String caption, bool viewOnce) async {
    if (_notes) {
      final media = ref.read(mediaServiceProvider);
      final notes = ref.read(savedNotesProvider.notifier);
      for (final (index, file) in files.indexed) {
        final attachment = await media.upload(file);
        await notes.add(index == files.length - 1 ? caption : '', attachment: attachment);
      }
      return;
    }
    final reply = _takeReply();
    if (mounted) setState(() {});
    final userId = ref.read(authControllerProvider).session?.userId ?? '';
    final transcription = ref.read(transcriptionProvider.notifier);
    final transcribe = !viewOnce && ref.read(appPreferencesProvider).transcribeOnSend(userId) && transcription.ready;
    for (final (index, prepared) in files.indexed) {
      var file = prepared;
      if (transcribe && file.kind == AttachmentKind.audio) {
        try {
          file = file.withTranscript(await transcription.transcribe(file.bytes));
        } on TranscriptionException {
          file = prepared;
        }
      }
      final last = index == files.length - 1;
      await _chat.sendFile(widget.peerId, file, caption: last ? caption : '', replyTo: index == 0 ? reply : null, viewOnce: viewOnce);
    }
  }

  String _nameOf(String senderId) {
    final userId = ref.read(authControllerProvider).session?.userId;
    if (senderId == userId) return tx(en: 'You', pt: 'Você', es: 'Tú');
    if (_group) return ref.read(groupMemberProvider(senderId)).name;
    return ref.read(contactProvider(senderId))?.name ?? tx(en: 'Unknown', pt: 'Desconhecido', es: 'Desconocido');
  }

  Future<void> _jumpTo(String messageId) async {
    if (!_scrollTo(messageId, duration: const Duration(milliseconds: 400))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tx(
              en: 'Original message not available on this device.',
              pt: 'Mensagem original não disponível neste aparelho.',
              es: 'Mensaje original no disponible en este dispositivo.',
            ),
          ),
        ),
      );
      return;
    }
    setState(() {
      _hits = [messageId];
      _hit = 0;
    });
    await Future<void>.delayed(const Duration(milliseconds: 1900));
    if (mounted && !_searching) setState(() => _hits = const []);
  }

  Future<void> _delete(ChatMessage message, bool mine) async {
    if (_notes) {
      await ref.read(savedNotesProvider.notifier).delete(message.id);
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        title: Text(
          tx(en: 'Delete message?', pt: 'Apagar mensagem?', es: '¿Borrar mensaje?'),
          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          TextButton(
            key: const ValueKey('delete_for_me'),
            onPressed: () => Navigator.pop(dialogContext, 'me'),
            child: Text(
              tx(en: 'Delete for me', pt: 'Apagar para mim', es: 'Borrar para mí'),
              style: const TextStyle(color: AppColors.neonRed),
            ),
          ),
          if (mine)
            TextButton(
              key: const ValueKey('delete_for_everyone'),
              onPressed: () => Navigator.pop(dialogContext, 'everyone'),
              child: Text(
                tx(en: 'Delete for everyone', pt: 'Apagar para todos', es: 'Borrar para todos'),
                style: const TextStyle(color: AppColors.neonRed),
              ),
            ),
        ],
      ),
    );
    switch (choice) {
      case 'me':
        _chat.deleteMessage(widget.peerId, message.id);
      case 'everyone':
        await _chat.deleteForEveryone(widget.peerId, message.id);
    }
  }

  Future<void> _sendContent(AttachmentSource source) async {
    if (source == AttachmentSource.activity) {
      if (!_notes) await showActivityPicker(context, ref, widget.peerId);
      return;
    }
    final userId = ref.read(authControllerProvider).session?.userId ?? '';
    final MessageContent? content;
    if (source == AttachmentSource.poll && _notes) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tx(
              en: 'Polls need other people to vote.',
              pt: 'Enquetes precisam de outras pessoas votando.',
              es: 'Las encuestas necesitan que otras personas voten.',
            ),
          ),
        ),
      );
      return;
    } else if (source == AttachmentSource.poll) {
      content = await showCreatePoll(context);
    } else if (source == AttachmentSource.contact) {
      content = await showShareContact(context, excludeId: widget.peerId);
    } else if (source == AttachmentSource.location) {
      content = await showShareLocation(context, allowLive: !_notes);
    } else {
      content = null;
    }
    if (content == null || !mounted || userId.isEmpty) return;
    if (_notes) {
      await ref.read(savedNotesProvider.notifier).add('', content: content);
      return;
    }
    final reply = _takeReply();
    if (mounted) setState(() {});
    final id = await _chat.sendContent(widget.peerId, content, replyTo: reply);
    if (id != null && content is LocationContent && content.live) {
      ref.read(liveLocationProvider.notifier).start(widget.peerId, id, DateTime.fromMillisecondsSinceEpoch(content.liveUntil));
    }
  }

  Future<void> _sendGif(GifResult gif) async {
    final bytes = await ref.read(gifServiceProvider).full(gif);
    if (_notes) {
      final prepared = await PreparedFile.prepare(bytes, 'gif.gif', asImage: true);
      if (prepared.mime != 'image/gif') return;
      final attachment = await ref.read(mediaServiceProvider).upload(prepared);
      await ref
          .read(savedNotesProvider.notifier)
          .add(
            '',
            attachment: attachment,
            content: GifContent(title: gif.title),
          );
      return;
    }
    final reply = _takeReply();
    if (mounted) setState(() {});
    await _chat.sendGif(widget.peerId, bytes, gif.title, replyTo: reply);
  }

  Future<void> _sendSticker(StickerPick pick) async {
    if (_notes) {
      final notes = ref.read(savedNotesProvider.notifier);
      switch (pick) {
        case BuiltinPick(:final id):
          await notes.add('', content: StickerContent(builtin: id));
        case SavedPick(:final sticker):
          await notes.add('', attachment: sticker.attachment, content: const StickerContent());
        case KitchenPick(:final mix):
          await notes.add('', attachment: await kitchenAttachment(ref, mix), content: const StickerContent());
      }
      return;
    }
    final reply = _takeReply();
    if (mounted) setState(() {});
    switch (pick) {
      case BuiltinPick(:final id):
        await _chat.sendSticker(widget.peerId, builtin: id, replyTo: reply);
      case SavedPick(:final sticker):
        await _chat.sendSticker(widget.peerId, attachment: sticker.attachment, replyTo: reply);
      case KitchenPick(:final mix):
        await _chat.sendSticker(widget.peerId, attachment: await kitchenAttachment(ref, mix), replyTo: reply);
    }
  }

  Future<void> _keepForever(ChatMessage message) async {
    final attachment = message.attachment!;
    final messenger = ScaffoldMessenger.of(context);
    final keep = !(ref.read(permanentMediaProvider).value?.contains(attachment.blobId) ?? false);
    try {
      await ref.read(mediaServiceProvider).setPermanent(attachment, keep, holders: _holders(message));
      ref.invalidate(permanentMediaProvider);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            keep
                ? tx(
                    en: 'This media will never be removed by cleanup.',
                    pt: 'Esta mídia nunca será apagada pela limpeza.',
                    es: 'Este archivo nunca se borrará en la limpieza.',
                  )
                : tx(
                    en: 'This media follows the cleanup settings again.',
                    pt: 'Esta mídia volta a seguir as regras de limpeza.',
                    es: 'Este archivo vuelve a seguir las reglas de limpieza.',
                  ),
          ),
        ),
      );
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
    }
  }

  Future<void> _saveSticker(ChatMessage message) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(savedStickersProvider.notifier).save(message.attachment!, _holders(message));
      messenger.showSnackBar(
        SnackBar(
          content: Text(tx(en: 'Saved to "My stickers"!', pt: 'Salva em "Minhas Figurinhas"!', es: '¡Guardado en "Mis stickers"!')),
        ),
      );
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(stickerError(error)), backgroundColor: AppColors.neonRed));
    }
  }

  List<String> _holders(ChatMessage message) => _group
      ? {message.senderId, ?ref.read(authControllerProvider).session?.userId, ...?ref.read(chatControllerProvider).groups[widget.peerId]?.members}.toList()
      : {message.senderId, widget.peerId, ?ref.read(authControllerProvider).session?.userId}.toList();

  Future<void> _openViewOnce(ChatMessage message) async {
    await showViewOnce(context, message, _holders(message));
    await _chat.markViewed(widget.peerId, message.id);
  }

  MessageCallbacks _callbacks(ChatMessage message, bool mine) {
    final canDelete = mine || _notes;
    final deleteCb = canDelete ? () => _delete(message, mine) : null;
    if (message.viewOnce) {
      return MessageCallbacks(onDelete: deleteCb, onOpenViewOnce: !mine && !message.viewed ? () => _openViewOnce(message) : null);
    }
    if (_notes) {
      return MessageCallbacks(
        onDelete: deleteCb,
        onCopy: () => Clipboard.setData(ClipboardData(text: message.text)),
      );
    }
    return MessageCallbacks(
      onDelete: deleteCb,
      onReply: () => setState(() {
        _editing = null;
        _replyTo = message;
      }),
      onReact: (emoji) => _chat.react(widget.peerId, message.id, emoji),
      onCopy: message.text.isEmpty ? null : () => Clipboard.setData(ClipboardData(text: message.text)),
      onForward: message.content is PollContent ? null : () => showForwardDialog(context, [message]),
      onEdit: mine && message.text.isNotEmpty && message.attachment == null
          ? () => setState(() {
              _replyTo = null;
              _editing = message;
            })
          : null,
      onSave: message.attachment == null ? null : () => saveAttachment(context, ref, message.attachment!, holders: _holders(message)),
      onRetry: mine && message.status == DeliveryStatus.failed ? () => _chat.retry(widget.peerId, message.id) : null,
      onQuoteTap: _jumpTo,
      onVote: message.content is PollContent ? (choices) => _chat.vote(widget.peerId, message.id, choices) : null,
      onSaveSticker: message.attachment?.isImage ?? false ? () => _saveSticker(message) : null,
      onKeepForever: message.attachment == null ? null : () => _keepForever(message),
      keptForever: message.attachment != null && (ref.watch(permanentMediaProvider).value?.contains(message.attachment!.blobId) ?? false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final desktop = MediaQuery.sizeOf(context).width >= ChatArea.desktopBreakpoint;
    final contact = _notes ? null : ref.watch(contactProvider(widget.peerId));
    final messages = _notes
        ? ref.watch(savedNotesProvider.select((state) => state.notes))
        : ref.watch(chatControllerProvider.select((chat) => chat.messagesFor(widget.peerId)));
    final outgoing = _notes ? const <OutgoingMedia>[] : ref.watch(outgoingMediaProvider.select((state) => state[widget.peerId] ?? const <OutgoingMedia>[]));
    final warning = !_notes && ref.watch(chatControllerProvider.select((chat) => chat.identityWarnings.contains(widget.peerId)));
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final group = _group ? ref.watch(chatControllerProvider.select((chat) => chat.groups[widget.peerId])) : null;
    final inGroup = _group && ref.watch(chatControllerProvider.select((chat) => chat.inGroup(widget.peerId)));
    final canSend = !_group || (inGroup && (group?.canSend(userId) ?? false));
    final call = _notes || _group ? null : ref.watch(callControllerProvider);
    final groupCall = _group ? ref.watch(groupCallControllerProvider) : null;
    final groupCallHere = groupCall != null && groupCall.joined && groupCall.groupId == widget.peerId;
    final callHere = (call != null && !call.ringing && call.peerId == widget.peerId) || groupCallHere;
    final narrow = MediaQuery.sizeOf(context).width < 700;
    final chatVisible = _chatInCall ?? !narrow;
    final enlarged = callHere && !chatVisible;
    final sideBySide = callHere && chatVisible && !narrow;
    if (!callHere && _chatInCall != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _chatInCall = null);
      });
    }
    void toggleChat() => setState(() => _chatInCall = !chatVisible);
    Widget callView({bool compact = false, bool beside = false}) => groupCallHere
        ? GroupCallView(compact: compact, onOpen: toggleChat, onToggleChat: toggleChat)
        : ActiveCallView(compact: compact, chatVisible: beside, onToggleChat: toggleChat);
    final conversation = [
      if (_group) GroupCallBanner(groupId: widget.peerId),
      if (warning) _IdentityWarning(onTrust: () => _chat.trustIdentity(widget.peerId)),
      Expanded(
        child: StyledConversation(
          peerId: widget.peerId,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: messages.isEmpty && outgoing.isEmpty
                  ? _EmptyConversation(notes: _notes)
                  : ActivityConversation(
                      conversation: widget.peerId,
                      child: ConversationGallery(messages: messages, holdersOf: _holders, child: _messageList(messages, contact, outgoing)),
                    ),
            ),
          ),
        ),
      ),
      if (_group && !canSend)
        GroupNotice(group: group, member: inGroup)
      else if (_notes || contact != null || _group)
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: ChatInput(
              key: ValueKey('input_${widget.peerId}'),
              peerId: widget.peerId,
              onSend: _send,
              onSendFiles: _editing != null ? null : _sendFiles,
              onSendPicked: _editing != null || _notes ? null : _sendPicked,
              onWarm: _warm,
              onKeepWarm: _keepWarm,
              replyTo: _replyTo,
              replyName: _replyTo == null ? '' : _nameOf(_replyTo!.senderId),
              editing: _editing,
              onCancelComposer: _cancelComposer,
              onSendContent: _sendContent,
              onSendGif: _editing != null ? null : _sendGif,
              onSendSticker: _editing != null ? null : _sendSticker,
              allowViewOnce: !_group && !_notes,
              allowActivity: !_notes,
            ),
          ),
        ),
    ];
    return DesktopDropZone(
      onSend: (files, caption) => _sendFiles(files, caption, false),
      onSendPicked: _notes || _editing != null
          ? null
          : (files, caption, quality) => _sendPicked(files, document: false, caption: caption, viewOnce: false, quality: quality),
      onWarm: _warm,
      onKeepWarm: _keepWarm,
      hd: () => MediaQuality.fromString(ref.read(appPreferencesProvider).mediaSendQuality(userId)) == MediaQuality.original,
      child: Container(
        color: AppColors.mainBackground,
        child: Column(
          children: [
            if (!enlarged) ...[
              if (_searching)
                _SearchBar(
                  controller: _searchController,
                  focusNode: _searchFocus,
                  total: _hits.length,
                  index: _hit,
                  onChanged: (query) => _search(messages, query),
                  onNext: () => _step(1),
                  onPrevious: () => _step(-1),
                  onClose: _closeSearch,
                ),
              if (_searching && _showResults && _searchController.text.trim().isNotEmpty)
                _SearchResults(
                  results: [
                    for (final id in _hits)
                      if (messages.where((message) => message.id == id).firstOrNull case final message?)
                        (
                          name: _nameOf(message.senderId),
                          when: ChatTime.listLabel(message.sentAt),
                          snippet: searchSnippet(message, _searchController.text) ?? message.preview,
                        ),
                  ],
                  onPick: _pick,
                )
              else if (_searching)
                const SizedBox.shrink()
              else if (_notes)
                _NotesHeader(desktop: desktop, onBack: widget.onBack, onSearch: _startSearch)
              else if (_group)
                GroupHeader(groupId: widget.peerId, desktop: desktop, onBack: widget.onBack, onSearch: _startSearch)
              else
                _ContactHeader(
                  peerId: widget.peerId,
                  contact: contact,
                  desktop: desktop,
                  onBack: widget.onBack,
                  onSearch: _startSearch,
                  onOpenMessage: _jumpTo,
                  call: call,
                  onCall: _startCall,
                ),
              Divider(color: AppColors.border, height: 1),
            ],
            Expanded(
              child: sideBySide
                  ? Row(
                      children: [
                        Expanded(flex: 3, child: callView(beside: true)),
                        VerticalDivider(width: 1, color: AppColors.border),
                        SizedBox(width: 400, child: Column(children: conversation)),
                      ],
                    )
                  : Column(
                      children: [
                        if (callHere)
                          if (enlarged) Expanded(child: callView()) else SizedBox(height: 68, child: callView(compact: true)),
                        if (!enlarged) ...conversation,
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startCall(CallKind kind) async {
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(callControllerProvider.notifier);
    if (ref.read(callControllerProvider) != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(tx(en: 'You are already on a call.', pt: 'Você já está em uma chamada.', es: 'Ya estás en una llamada.')),
        ),
      );
      return;
    }
    final started = await startWithMicrophone(
      context,
      ref,
      () => controller.start(widget.peerId, kind),
      microphoneFailed: () => controller.lastMediaError != null,
    );
    if (started || !mounted || controller.lastMediaError != null) return;
    messenger.showSnackBar(SnackBar(content: Text(endedMessage(CallEndReason.unavailable)), backgroundColor: AppColors.neonRed));
  }

  Widget _messageList(List<ChatMessage> messages, Contact? contact, List<OutgoingMedia> outgoing) {
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final own = ref.watch(ownIdentityProvider);
    final current = _hits.isEmpty ? null : _hits[_hit];
    final groups = groupConsecutivePhotos(messages);
    final pairs = pairConsecutiveStickers(messages);
    final paired = pairs.values.toSet();
    _shown = messages;
    _photoGroups = groups;
    _stickerLeaders = {for (final MapEntry(key: first, value: second) in pairs.entries) second: first};
    final ids = {for (final message in messages) message.id};
    _rowKeys.removeWhere((id, _) => !ids.contains(id));
    Widget keep(String id, Widget child) => KeyedSubtree(
      key: _rowKeys.putIfAbsent(id, () => GlobalObjectKey('${widget.peerId}/$id')),
      child: KeyedSubtree(key: ValueKey(id), child: child),
    );
    final spacing = ref.watch(appearanceProvider.select((s) => s.spacing.gap));
    return ScrollablePositionedList.builder(
      itemScrollController: _items,
      itemPositionsListener: _positions,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 12),
      itemCount: messages.length + outgoing.length,
      itemBuilder: (context, position) {
        if (position < outgoing.length) {
          final item = outgoing[outgoing.length - 1 - position];
          return KeyedSubtree(
            key: ValueKey(item.id),
            child: OutgoingMediaBubble(item: item),
          );
        }
        final reversed = position - outgoing.length;
        final index = messages.length - 1 - reversed;
        final message = messages[index];
        final group = groups[index];
        if (group != null && group.leader != index) {
          return const SizedBox.shrink();
        }
        if (group != null && group.leader == index) {
          final groupMessages = [for (final i in group.indices) messages[i]];
          return keep(
            message.id,
            MessageRow(
              message: message,
              mine: message.isMine(userId),
              showDate: index == 0 || !ChatTime.sameDay(messages[index - 1].date, message.date),
              userId: userId,
              highlighted: message.id == current,
              senderName: message.isMine(userId) ? own.name : (_group ? ref.watch(groupMemberProvider(message.senderId)).name : contact?.name ?? ''),
              senderPhoto: message.isMine(userId) ? own.profile.photoBytes : (_group ? ref.watch(groupMemberProvider(message.senderId)).photo : contact?.photo),
              showSenderName:
                  _group &&
                  (index == 0 || messages[index - 1].senderId != message.senderId || index == 0 || !ChatTime.sameDay(messages[index - 1].date, message.date)),
              replyName: null,
              showStatus: message.isMine(userId) && !_notes,
              callbacks: _callbacks(message, message.isMine(userId)),
              holders: _holders(message),
              photos: groupMessages,
              spacing: spacing,
            ),
          );
        }
        if (paired.contains(index)) return const SizedBox.shrink();
        Widget row(int at, {bool avatar = true, double? sticker, bool named = true}) {
          final message = messages[at];
          final mine = message.isMine(userId);
          final showDate = at == 0 || !ChatTime.sameDay(messages[at - 1].date, message.date);
          return MessageRow(
            key: ValueKey('row_${message.id}'),
            message: message,
            mine: mine,
            showDate: showDate && sticker == null,
            userId: userId,
            highlighted: message.id == current,
            senderName: mine ? own.name : (_group ? ref.watch(groupMemberProvider(message.senderId)).name : contact?.name ?? ''),
            senderPhoto: mine ? own.profile.photoBytes : (_group ? ref.watch(groupMemberProvider(message.senderId)).photo : contact?.photo),
            showSenderName: named && _group && (at == 0 || messages[at - 1].senderId != message.senderId || showDate),
            replyName: message.replyTo == null ? null : _nameOf(message.replyTo!.senderId),
            showStatus: mine && !_notes,
            callbacks: _callbacks(message, mine),
            holders: _holders(message),
            spacing: spacing,
            avatar: avatar,
            compact: sticker != null,
            stickerSize: sticker ?? StickerMessage.defaultSize,
          );
        }

        final partner = pairs[index];
        if (partner != null) {
          final mine = message.isMine(userId);
          return keep(
            message.id,
            LayoutBuilder(
              builder: (context, constraints) {
                const avatarWidth = 40.0;
                const around = 28.0;
                final side = ((constraints.maxWidth - avatarWidth - around * 2) / 2).clamp(48.0, StickerMessage.defaultSize).floorToDouble();
                final plain = (side + around).ceil();
                final withAvatar = plain + avatarWidth.toInt();
                return Column(
                  children: [
                    if (index == 0 || !ChatTime.sameDay(messages[index - 1].date, message.date)) DateHeader(date: message.date),
                    Row(
                      key: ValueKey('sticker_pair_${message.id}'),
                      mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Flexible(
                          flex: mine ? plain : withAvatar,
                          child: row(index, avatar: !mine, sticker: side),
                        ),
                        Flexible(
                          flex: mine ? withAvatar : plain,
                          child: row(partner, avatar: mine, sticker: side, named: false),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          );
        }
        return keep(message.id, row(index));
      },
    );
  }
}

class _ContactHeader extends ConsumerWidget {
  const _ContactHeader({
    required this.peerId,
    required this.contact,
    required this.desktop,
    required this.onBack,
    required this.onSearch,
    required this.onOpenMessage,
    required this.call,
    required this.onCall,
  });

  final String peerId;
  final Contact? contact;
  final bool desktop;
  final VoidCallback? onBack;
  final VoidCallback onSearch;
  final ValueChanged<String> onOpenMessage;
  final Call? call;
  final ValueChanged<CallKind> onCall;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contact = this.contact;
    final presence = contact?.presence;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: desktop ? 16 : 8, vertical: 8),
      color: AppColors.mainBackground,
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            if (!desktop && onBack != null) ...[
              IconButton(
                key: const ValueKey('chat_back'),
                tooltip: tx(en: 'Back', pt: 'Voltar', es: 'Volver'),
                icon: Icon(Icons.arrow_back, color: AppColors.textPrimary, size: 20),
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: onBack,
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: InkWell(
                key: const ValueKey('chat_header_profile'),
                onTap: contact == null ? null : () => showFriendProfile(context, friendId: peerId, onSearch: onSearch, onOpenMessage: onOpenMessage),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    children: [
                      StoryRing(
                        userId: contact?.id,
                        child: AppAvatar(photo: contact?.photo, name: contact?.name ?? '', presence: presence, statusBorderColor: AppColors.mainBackground),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              contact?.name ?? tx(en: 'Unknown', pt: 'Desconhecido', es: 'Desconocido'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: nameStyle(contact, TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15)),
                            ),
                            if (presence != null)
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      presence.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: presence.isReachable ? presence.color : AppColors.textSecondary,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  if (contact!.note.isNotEmpty) ...[
                                    const SizedBox(width: 4),
                                    Text('•', style: TextStyle(color: AppColors.textSecondary, fontSize: 10)),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        contact.note,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontStyle: FontStyle.italic),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            if (call != null && call!.outgoing && call!.phase == CallPhase.outgoing && call!.peerId == peerId) ...[
              Text(
                tx(en: 'Calling...', pt: 'Chamando...', es: 'Llamando...'),
                style: TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
              const SizedBox(width: 4),
              Consumer(
                builder: (context, ref, _) => IconButton(
                  key: const ValueKey('chat_call_cancel'),
                  onPressed: ref.read(callControllerProvider.notifier).hangUp,
                  icon: const Icon(Icons.close, color: Colors.redAccent, size: 20),
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  tooltip: tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
                ),
              ),
            ] else if (desktop) ...[
              HeaderAction(
                onPressed: onSearch,
                icon: Icons.search,
                color: AppColors.textMuted,
                tooltip: tx(en: 'Search in chat', pt: 'Pesquisar na conversa', es: 'Buscar en el chat'),
              ),
              if (contact != null) ...[
                const SizedBox(width: 6),
                HeaderAction(
                  key: const ValueKey('chat_call_video'),
                  onPressed: () => onCall(CallKind.video),
                  icon: Icons.videocam,
                  color: AppColors.textMuted,
                  tooltip: tx(en: 'Video call', pt: 'Chamada de Vídeo', es: 'Videollamada'),
                ),
                const SizedBox(width: 6),
                HeaderAction(
                  key: const ValueKey('chat_call_voice'),
                  onPressed: () => onCall(CallKind.voice),
                  icon: Icons.call,
                  color: AppColors.textMuted,
                  tooltip: tx(en: 'Voice call', pt: 'Chamada de Voz', es: 'Llamada de voz'),
                ),
              ],
            ] else ...[
              IconButton(
                icon: Icon(Icons.search, color: AppColors.textMuted, size: 20),
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: tx(en: 'Search', pt: 'Pesquisar', es: 'Buscar'),
                onPressed: onSearch,
              ),
              if (contact != null)
                PopupMenuButton<CallKind>(
                  key: const ValueKey('chat_call_menu'),
                  icon: Icon(Icons.call, color: AppColors.textMuted, size: 20),
                  tooltip: tx(en: 'Call', pt: 'Ligar', es: 'Llamar'),
                  color: AppColors.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  onSelected: onCall,
                  itemBuilder: (_) => [
                    for (final (kind, icon, color, label) in [
                      (CallKind.voice, Icons.call_rounded, Colors.greenAccent, tx(en: 'Voice call', pt: 'Chamada de Voz', es: 'Llamada de voz')),
                      (CallKind.video, Icons.videocam_rounded, AppColors.cyanSecondary, tx(en: 'Video call', pt: 'Chamada de Vídeo', es: 'Videollamada')),
                    ])
                      PopupMenuItem(
                        value: kind,
                        child: Row(
                          children: [
                            Icon(icon, color: color, size: 18),
                            const SizedBox(width: 10),
                            Text(label, style: TextStyle(color: AppColors.textPrimary, fontSize: 13)),
                          ],
                        ),
                      ),
                  ],
                ),
              if (contact != null)
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, color: AppColors.textMuted, size: 20),
                  tooltip: tx(en: 'More options', pt: 'Mais opções', es: 'Más opciones'),
                  color: AppColors.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  onSelected: (value) {
                    switch (value) {
                      case 'profile':
                        showFriendProfile(context, friendId: peerId, onSearch: onSearch, onOpenMessage: onOpenMessage);
                      case 'ephemeral':
                        EphemeralSettingsDialog.showForConversation(context, ref, peerId);
                      case 'safety_number':
                        SafetyNumberDialog.showForPeer(context, ref, peerId: peerId, peerName: contact.name);
                      case 'customize':
                        showFriendStyleDialog(context, peerId, contact.name);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'profile',
                      child: Row(
                        children: [
                          Icon(Icons.person_outline, color: AppColors.neonCyan, size: 18),
                          const SizedBox(width: 10),
                          Text(
                            tx(en: 'View profile', pt: 'Ver Perfil', es: 'Ver perfil'),
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'ephemeral',
                      child: Row(
                        children: [
                          Icon(Icons.timer_outlined, color: AppColors.neonCyan, size: 18),
                          const SizedBox(width: 10),
                          Text(
                            tx(en: 'Disappearing messages', pt: 'Mensagens temporárias', es: 'Mensajes temporales'),
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      key: const ValueKey('chat_menu_customize'),
                      value: 'customize',
                      child: Row(
                        children: [
                          Icon(Icons.palette_outlined, color: AppColors.neonCyan, size: 18),
                          const SizedBox(width: 10),
                          Text(
                            tx(en: 'Customize chat', pt: 'Personalizar conversa', es: 'Personalizar chat'),
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'safety_number',
                      child: Row(
                        children: [
                          Icon(Icons.verified_user_outlined, color: AppColors.neonCyan, size: 18),
                          const SizedBox(width: 10),
                          Text(
                            tx(en: 'Safety number', pt: 'Código de segurança', es: 'Número de seguridad'),
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NotesHeader extends StatelessWidget {
  const _NotesHeader({required this.desktop, required this.onBack, required this.onSearch});

  final bool desktop;
  final VoidCallback? onBack;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: desktop ? 16 : 8, vertical: 10),
      color: AppColors.mainBackground,
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            if (!desktop && onBack != null) ...[
              IconButton(
                key: const ValueKey('chat_back'),
                tooltip: tx(en: 'Back', pt: 'Voltar', es: 'Volver'),
                icon: Icon(Icons.arrow_back, color: AppColors.textPrimary, size: 22),
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                onPressed: onBack,
              ),
              const SizedBox(width: 4),
            ],
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.neonCyan.withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.neonCyan.withValues(alpha: 0.6)),
              ),
              child: Icon(Icons.bookmark_rounded, color: AppColors.neonCyan, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tx(en: 'Saved messages', pt: 'Mensagens Salvas', es: 'Mensajes guardados'),
                    style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tx(
                      en: 'Personal notes • End-to-end encrypted',
                      pt: 'Notas Pessoais • Criptografia de ponta a ponta',
                      es: 'Notas personales • Cifrado de extremo a extremo',
                    ),
                    style: TextStyle(color: AppColors.neonCyan, fontSize: 11, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(Icons.search, color: AppColors.textMuted, size: 22),
              tooltip: tx(en: 'Search saved messages', pt: 'Pesquisar nas mensagens salvas', es: 'Buscar en mensajes guardados'),
              onPressed: onSearch,
            ),
          ],
        ),
      ),
    );
  }
}

typedef _SearchResult = ({String name, String when, String snippet});

class _SearchResults extends StatelessWidget {
  const _SearchResults({required this.results, required this.onPick});

  final List<_SearchResult> results;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('chat_search_results'),
      color: AppColors.mainBackground,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280),
        child: results.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  tx(en: 'No messages found.', pt: 'Nenhuma mensagem encontrada.', es: 'No se encontraron mensajes.'),
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
              )
            : ListView.builder(
                shrinkWrap: true,
                itemCount: results.length,
                itemBuilder: (context, index) {
                  final result = results[index];
                  return ListTile(
                    key: ValueKey('chat_search_result_$index'),
                    dense: true,
                    onTap: () => onPick(index),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            result.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(result.when, style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                      ],
                    ),
                    subtitle: Text(
                      result.snippet,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.focusNode,
    required this.total,
    required this.index,
    required this.onChanged,
    required this.onNext,
    required this.onPrevious,
    required this.onClose,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final int total;
  final int index;
  final ValueChanged<String> onChanged;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.mainBackground,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            IconButton(
              tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
              icon: Icon(Icons.arrow_back, color: AppColors.textPrimary, size: 20),
              onPressed: onClose,
            ),
            Expanded(
              child: TextField(
                key: const ValueKey('chat_search'),
                controller: controller,
                focusNode: focusNode,
                onChanged: onChanged,
                onSubmitted: (_) => onNext(),
                style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
                cursorColor: AppColors.neonCyan,
                decoration: InputDecoration(
                  hintText: tx(en: 'Search in chat...', pt: 'Pesquisar na conversa...', es: 'Buscar en el chat...'),
                  hintStyle: TextStyle(color: AppColors.textSecondary),
                  border: InputBorder.none,
                ),
              ),
            ),
            if (controller.text.isNotEmpty) Text(total == 0 ? '0/0' : '${index + 1}/$total', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
            IconButton(
              tooltip: tx(en: 'Older', pt: 'Anterior', es: 'Anterior'),
              icon: Icon(Icons.keyboard_arrow_up, color: AppColors.textMuted),
              onPressed: total == 0 ? null : onNext,
            ),
            IconButton(
              tooltip: tx(en: 'Newer', pt: 'Próximo', es: 'Siguiente'),
              icon: Icon(Icons.keyboard_arrow_down, color: AppColors.textMuted),
              onPressed: total == 0 ? null : onPrevious,
            ),
          ],
        ),
      ),
    );
  }
}

class _IdentityWarning extends StatelessWidget {
  const _IdentityWarning({required this.onTrust});

  final VoidCallback onTrust;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.orange.withValues(alpha: 0.15),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Colors.orangeAccent),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tx(
                  en: 'This contact\'s security key changed. Confirm with them before trusting the new key.',
                  pt: 'A chave de segurança deste contato mudou. Confirme com ele antes de confiar na nova chave.',
                  es: 'La clave de seguridad de este contacto cambió. Confírmalo antes de confiar en la nueva clave.',
                ),
                style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
              ),
            ),
            TextButton(
              key: const ValueKey('trust_identity'),
              onPressed: onTrust,
              child: Text(tx(en: 'TRUST', pt: 'CONFIAR', es: 'CONFIAR')),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyConversation extends StatelessWidget {
  const _EmptyConversation({required this.notes});

  final bool notes;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(notes ? Icons.bookmark_border_rounded : Icons.lock_outline_rounded, size: 44, color: AppColors.textSecondary),
          const SizedBox(height: 12),
          Text(
            notes
                ? tx(en: 'Write notes only you can read', pt: 'Escreva notas que só você pode ler', es: 'Escribe notas que solo tú puedes leer')
                : tx(
                    en: 'Messages are end-to-end encrypted',
                    pt: 'As mensagens são criptografadas de ponta a ponta',
                    es: 'Los mensajes están cifrados de extremo a extremo',
                  ),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.ink(0.7), fontSize: 14, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}
