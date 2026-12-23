import 'dart:async';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../models/chat_message.dart';
import '../models/photo_grouping.dart';
import '../models/message_content.dart';
import '../utils/chat_time.dart';
import 'attachments.dart';
import 'copy_image.dart';
import 'confirm_link.dart';
import 'expressive_messages.dart';
import 'chat_backdrop.dart';
import 'expressive_panel.dart';
import 'link_safety.dart';
import 'photo_grid.dart';
import 'rich_content.dart';
import 'swipe_to_reply.dart';
import 'view_once.dart';

const quickReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

const _emojiFonts = ['Noto Color Emoji', 'Apple Color Emoji', 'Segoe UI Emoji', 'system-ui', 'sans-serif'];

class MessageCallbacks {
  const MessageCallbacks({
    this.onDelete,
    this.onReply,
    this.onReact,
    this.onCopy,
    this.onForward,
    this.onEdit,
    this.onSave,
    this.onRetry,
    this.onQuoteTap,
    this.onOpenViewOnce,
    this.onVote,
    this.onSaveSticker,
    this.onKeepForever,
    this.keptForever = false,
  });

  final VoidCallback? onDelete;
  final VoidCallback? onReply;
  final ValueChanged<String>? onReact;
  final VoidCallback? onCopy;
  final VoidCallback? onForward;
  final VoidCallback? onEdit;
  final VoidCallback? onSave;
  final VoidCallback? onRetry;
  final ValueChanged<String>? onQuoteTap;
  final VoidCallback? onOpenViewOnce;
  final ValueChanged<List<int>>? onVote;
  final VoidCallback? onSaveSticker;
  final VoidCallback? onKeepForever;
  final bool keptForever;
}

Future<void> showFullEmojiPicker(BuildContext context, ValueChanged<String> onPick) {
  final desktop = MediaQuery.sizeOf(context).width >= 700;
  final picker = SizedBox(
    height: desktop ? 360 : MediaQuery.sizeOf(context).height * 0.45,
    width: desktop ? 400 : double.infinity,
    child: EmojiPicker(
      onEmojiSelected: (_, emoji) {
        Navigator.pop(context);
        onPick(emoji.emoji);
      },
      config: Config(
        height: desktop ? 360 : 280,
        checkPlatformCompatibility: false,
        emojiViewConfig: EmojiViewConfig(backgroundColor: AppColors.background, noRecents: const EmojiNoRecents(), columns: desktop ? 9 : 7, emojiSizeMax: 28),
        categoryViewConfig: CategoryViewConfig(
          backgroundColor: AppColors.surface,
          indicatorColor: AppColors.neonCyan,
          iconColorSelected: AppColors.neonCyan,
          iconColor: AppColors.ink(0.54),
        ),
        bottomActionBarConfig: BottomActionBarConfig(backgroundColor: AppColors.surface, buttonColor: AppColors.surface, buttonIconColor: AppColors.neonCyan),
        searchViewConfig: SearchViewConfig(backgroundColor: AppColors.background, buttonIconColor: AppColors.neonCyan),
      ),
    ),
  );
  if (desktop) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(backgroundColor: AppColors.surface, clipBehavior: Clip.antiAlias, child: picker),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    builder: (_) => SafeArea(child: picker),
  );
}

class DateHeader extends StatelessWidget {
  const DateHeader({super.key, required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 8),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.dialogBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        ChatTime.dateHeader(date),
        style: TextStyle(color: AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    ),
  );
}

class MessageRow extends StatefulWidget {
  const MessageRow({
    super.key,
    required this.message,
    required this.mine,
    required this.showDate,
    required this.senderName,
    required this.userId,
    required this.callbacks,
    this.holders = const [],
    this.senderPhoto,
    this.replyName,
    this.highlighted = false,
    this.showStatus = true,
    this.showSenderName = false,
    this.photos,
    this.spacing = 12.0,
    this.avatar = true,
    this.compact = false,
    this.stickerSize = StickerMessage.defaultSize,
  });

  final ChatMessage message;
  final bool mine;
  final bool showDate;
  final String senderName;
  final String userId;
  final MessageCallbacks callbacks;
  final List<String> holders;
  final Uint8List? senderPhoto;
  final String? replyName;
  final bool highlighted;
  final bool showStatus;
  final bool showSenderName;
  final List<ChatMessage>? photos;
  final bool avatar;
  final bool compact;
  final double stickerSize;
  final double spacing;

  static const _nameColors = [
    Color(0xFF4FC3F7),
    Color(0xFFFFB74D),
    Color(0xFF81C784),
    Color(0xFFF06292),
    Color(0xFFBA68C8),
    Color(0xFFFFD54F),
    Color(0xFF4DB6AC),
    Color(0xFFE57373),
  ];

  static Color nameColor(String senderId) => _nameColors[senderId.codeUnits.fold(0, (sum, unit) => (sum * 31 + unit) & 0x7fffffff) % _nameColors.length];

  @override
  State<MessageRow> createState() => _MessageRowState();
}

class _MessageRowState extends State<MessageRow> {
  final _pressedImage = PressedImage();
  bool _hovering = false;
  bool _reactionPill = false;
  final _pillLink = LayerLink();
  final _pill = OverlayPortalController();
  final _pillGroup = Object();

  void _togglePill() {
    setState(() => _reactionPill = !_reactionPill);
    _reactionPill ? _pill.show() : _pill.hide();
  }

  void _closePill() {
    if (!_reactionPill) return;
    _pill.hide();
    setState(() => _reactionPill = false);
  }

  bool get _touch => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  MessageCallbacks get _actions => widget.callbacks;

  PopupMenuItem<String> _menuItem(String value, IconData icon, String label, {bool destructive = false}) => PopupMenuItem(
    value: value,
    height: 38,
    child: Row(
      children: [
        Icon(icon, size: 18, color: destructive ? Colors.redAccent : AppColors.ink(0.7)),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(color: destructive ? Colors.redAccent : AppColors.textPrimary, fontSize: 13)),
      ],
    ),
  );

  List<(String, IconData, String, VoidCallback?, bool)> _entries([ImageLoader? image]) => [
    if (_actions.onReply != null) ('reply', Icons.reply_rounded, tx(en: 'Reply', pt: 'Responder', es: 'Responder'), _actions.onReply!, false),
    if (image != null)
      ('copy_image', Icons.content_copy_rounded, tx(en: 'Copy', pt: 'Copiar', es: 'Copiar'), () => unawaited(copyImage(context, image)), false),
    if (_actions.onCopy != null)
      (
        'copy',
        image == null ? Icons.content_copy_rounded : Icons.text_fields_rounded,
        image == null ? tx(en: 'Copy', pt: 'Copiar', es: 'Copiar') : tx(en: 'Copy text', pt: 'Copiar texto', es: 'Copiar texto'),
        _actions.onCopy!,
        false,
      ),
    if (_actions.onSaveSticker != null)
      (
        'save_sticker',
        Icons.star_outline_rounded,
        tx(en: 'Save as sticker', pt: 'Salvar como figurinha', es: 'Guardar como sticker'),
        _actions.onSaveSticker!,
        false,
      ),
    if (_actions.onKeepForever != null)
      (
        'keep',
        _actions.keptForever ? Icons.push_pin : Icons.push_pin_outlined,
        _actions.keptForever
            ? tx(en: 'Stop keeping forever', pt: 'Não manter para sempre', es: 'Dejar de conservar para siempre')
            : tx(en: 'Keep media forever', pt: 'Manter mídia para sempre', es: 'Conservar para siempre'),
        _actions.onKeepForever!,
        false,
      ),
    if (_actions.onSave != null) ('save', Icons.download_rounded, tx(en: 'Save file', pt: 'Salvar arquivo', es: 'Guardar archivo'), _actions.onSave!, false),
    if (_actions.onForward != null) ('forward', Icons.shortcut_rounded, tx(en: 'Forward', pt: 'Encaminhar', es: 'Reenviar'), _actions.onForward!, false),
    if (_actions.onRetry != null) ('retry', Icons.refresh, tx(en: 'Try again', pt: 'Tentar novamente', es: 'Reintentar'), _actions.onRetry!, false),
    if (_actions.onEdit != null) ('edit', Icons.edit_outlined, tx(en: 'Edit', pt: 'Editar', es: 'Editar'), _actions.onEdit!, false),
    if (_actions.onDelete != null) ('delete', Icons.delete_outline_rounded, tx(en: 'Delete', pt: 'Apagar', es: 'Borrar'), _actions.onDelete!, true),
  ];

  Future<void> _contextMenu(Offset position) async {
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final entries = _entries(_pressedImage.current);
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(position & const Size(1, 1), Offset.zero & overlay.size),
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.ink(0.12)),
      ),
      elevation: 8,
      items: [for (final entry in entries) _menuItem(entry.$1, entry.$2, entry.$3, destructive: entry.$5)],
    );
    if (!mounted || selected == null) return;
    entries.firstWhere((entry) => entry.$1 == selected).$4?.call();
  }

  Future<void> _mobileSheet() async {
    await HapticFeedback.mediumImpact();
    if (!mounted) return;
    final entries = _entries();
    final react = _actions.onReact;
    final chosen = await showModalBottomSheet<VoidCallback>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheet) => Material(
        color: const Color(0xFF1B2230),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.ink(0.24), borderRadius: BorderRadius.circular(2)),
                ),
                const SizedBox(height: 14),
                if (react != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141923),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: AppColors.ink(0.12)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (final emoji in quickReactions)
                          InkWell(
                            onTap: () => Navigator.pop(sheet, () => react(emoji)),
                            borderRadius: BorderRadius.circular(20),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                              child: Text(emoji, style: const TextStyle(fontSize: 26, fontFamilyFallback: _emojiFonts)),
                            ),
                          ),
                        InkWell(
                          onTap: () => Navigator.pop(sheet, () => showFullEmojiPicker(context, react)),
                          borderRadius: BorderRadius.circular(20),
                          child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: Icon(
                              Icons.add,
                              size: 24,
                              color: AppColors.neonCyan,
                              semanticLabel: tx(en: 'More reactions', pt: 'Mais reações', es: 'Más reacciones'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Divider(color: AppColors.ink(0.1), height: 1),
                  const SizedBox(height: 6),
                ],
                for (final entry in entries)
                  ListTile(
                    key: ValueKey('message_action_${entry.$1}'),
                    leading: Icon(entry.$2, color: entry.$5 ? Colors.redAccent : AppColors.ink(0.7)),
                    title: Text(entry.$3, style: TextStyle(color: entry.$5 ? Colors.redAccent : AppColors.textPrimary)),
                    onTap: () => Navigator.pop(sheet, entry.$4),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    chosen?.call();
  }

  Widget _circleButton(IconData icon, String tooltip, VoidCallback onTap, {Key? key}) => Material(
    key: key,
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(16),
    elevation: 2,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      hoverColor: AppColors.neonCyan.withValues(alpha: 0.2),
      child: Tooltip(
        message: tooltip,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.ink(0.12)),
          ),
          child: Icon(icon, color: AppColors.ink(0.7), size: 16),
        ),
      ),
    ),
  );

  Widget _hoverActions() {
    final react = _actions.onReact;
    return Padding(
      padding: EdgeInsets.only(right: widget.mine ? 6 : 0, left: widget.mine ? 0 : 6, top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (react != null)
            OverlayPortal(
              controller: _pill,
              overlayChildBuilder: (_) => Align(
                alignment: Alignment.topLeft,
                child: CompositedTransformFollower(
                  link: _pillLink,
                  targetAnchor: Alignment.topCenter,
                  followerAnchor: Alignment.bottomCenter,
                  offset: const Offset(0, -6),
                  child: TapRegion(groupId: _pillGroup, onTapOutside: (_) => _closePill(), child: _reactionPillWidget(react)),
                ),
              ),
              child: CompositedTransformTarget(
                link: _pillLink,
                child: TapRegion(
                  groupId: _pillGroup,
                  child: _circleButton(
                    Icons.sentiment_satisfied_alt_outlined,
                    tx(en: 'React', pt: 'Reagir', es: 'Reaccionar'),
                    _togglePill,
                    key: ValueKey('message_react_${widget.message.id}'),
                  ),
                ),
              ),
            ),
          const SizedBox(width: 4),
          Builder(
            builder: (button) => _circleButton(Icons.keyboard_arrow_down_rounded, tx(en: 'More options', pt: 'Mais opções', es: 'Más opciones'), () {
              final box = button.findRenderObject()! as RenderBox;
              _contextMenu(box.localToGlobal(Offset(box.size.width / 2, box.size.height)));
            }, key: ValueKey('message_more_${widget.message.id}')),
          ),
        ],
      ),
    );
  }

  Widget _reactionPillWidget(ValueChanged<String> react) => Material(
    elevation: 8,
    borderRadius: BorderRadius.circular(24),
    color: AppColors.surface,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.ink(0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final emoji in quickReactions)
            InkWell(
              key: ValueKey('quick_reaction_$emoji'),
              onTap: () {
                _closePill();
                react(emoji);
              },
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Text(emoji, style: const TextStyle(fontSize: 20, fontFamilyFallback: _emojiFonts)),
              ),
            ),
          InkWell(
            onTap: () {
              _closePill();
              showFullEmojiPicker(context, react);
            },
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Icon(
                Icons.add,
                size: 20,
                color: AppColors.ink(0.7),
                semanticLabel: tx(en: 'More reactions', pt: 'Mais reações', es: 'Más reacciones'),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _quote(ReplyReference reply) {
    return GestureDetector(
      onTap: () => _actions.onQuoteTap?.call(reply.messageId),
      child: Container(
        margin: EdgeInsets.only(bottom: 4, left: widget.mine ? 40 : 0, right: widget.mine ? 0 : 40),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(8),
          border: Border(left: BorderSide(color: AppColors.neonCyan, width: 3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.replyName ?? '',
              style: TextStyle(color: AppColors.neonCyan, fontSize: 12, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 2),
            Text(
              reply.snippet,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppColors.ink(0.7), fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reactions() {
    final react = _actions.onReact;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final entry in widget.message.reactions.entries)
          GestureDetector(
            key: ValueKey('reaction_${widget.message.id}_${entry.key}'),
            onTap: react == null ? null : () => react(entry.key),
            child: Builder(
              builder: (context) {
                final mineReaction = entry.value.contains(widget.userId);
                return Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: mineReaction ? const Color(0xFF1D353D) : AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: mineReaction ? AppColors.neonCyan : AppColors.ink(0.12)),
                    boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 1))],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(entry.key, style: const TextStyle(fontSize: 14, fontFamilyFallback: _emojiFonts)),
                      if (entry.value.length > 1) ...[
                        const SizedBox(width: 4),
                        Text(
                          '${entry.value.length}',
                          style: TextStyle(color: mineReaction ? AppColors.neonCyan : AppColors.ink(0.7), fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _bubble(double maxWidth) {
    final message = widget.message;
    final mine = widget.mine;
    final style = ConversationStyle.maybeOf(context);
    final tint = style?.bubble ?? AppColors.neonCyan;
    final solid = style?.bubble != null;
    return Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: mine ? tint.withValues(alpha: solid ? 0.28 : 0.1) : AppColors.bubbleFriend,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(12),
          topRight: const Radius.circular(12),
          bottomLeft: Radius.circular(mine ? 12 : 0),
          bottomRight: Radius.circular(mine ? 0 : 12),
        ),
        border: Border.all(color: mine ? tint.withValues(alpha: solid ? 0.6 : 0.3) : AppColors.border),
      ),
      child: _messageText(message.text),
    );
  }

  TextStyle get _textStyle {
    final font = ConversationStyle.maybeOf(context)?.font;
    return TextStyle(color: AppColors.textPrimary, fontSize: 14.5 * (font?.scale ?? 1), fontFamily: font?.family);
  }

  Widget _messageText(String text) {
    final links = findLinks(text);
    if (links.isEmpty) {
      return Text(text, style: _textStyle);
    }
    final spans = <InlineSpan>[];
    var pos = 0;
    for (final link in links) {
      if (link.start > pos) {
        spans.add(TextSpan(text: text.substring(pos, link.start)));
      }
      spans.add(
        TextSpan(
          text: link.originalTextIn(text),
          style: TextStyle(color: AppColors.neonCyan, decoration: TextDecoration.underline),
          recognizer: TapGestureRecognizer()
            ..onTap = () {
              confirmAndOpenLink(context, link.uri);
            },
        ),
      );
      pos = link.end;
    }
    if (pos < text.length) {
      spans.add(TextSpan(text: text.substring(pos)));
    }
    return Text.rich(TextSpan(children: spans, style: _textStyle));
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final mine = widget.mine;
    final dateHeader = widget.showDate ? DateHeader(date: message.date) : null;
    if (message.deleted) return dateHeader ?? const SizedBox.shrink();
    final maxWidth = (MediaQuery.sizeOf(context).width * 0.45).clamp(280.0, 520.0);
    final content = Column(
      crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (widget.showSenderName && !mine)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(
              widget.senderName,
              key: ValueKey('sender_name_${message.id}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: MessageRow.nameColor(message.senderId), fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        if (message.forwarded)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.shortcut_rounded, size: 13, color: AppColors.textMuted),
                const SizedBox(width: 4),
                Text(
                  tx(en: 'Forwarded', pt: 'Encaminhada', es: 'Reenviado'),
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontStyle: FontStyle.italic),
                ),
              ],
            ),
          ),
        if (message.replyTo != null) _quote(message.replyTo!),
        if (message.viewOnce)
          ViewOnceBubble(message: message, mine: mine, onOpen: _actions.onOpenViewOnce)
        else if (message.content case final StickerContent sticker)
          BlobHolders(
            ids: widget.holders,
            child: StickerMessage(content: sticker, attachment: message.attachment, onSave: _actions.onSaveSticker, size: widget.stickerSize),
          )
        else if (message.content case final GifContent gif)
          BlobHolders(
            ids: widget.holders,
            child: GifMessage(content: gif, attachment: message.attachment!),
          )
        else if (message.content != null)
          ContentView(messageId: message.id, content: message.content!, mine: mine, userId: widget.userId, senderId: message.senderId, onVote: _actions.onVote)
        else ...[
          if (widget.photos != null)
            BlobHolders(
              ids: widget.holders,
              child: PhotoGrid(messages: widget.photos!),
            )
          else if (message.attachment != null)
            BlobHolders(
              ids: widget.holders,
              child: AttachmentView(attachment: message.attachment!, mine: mine),
            ),
          if (message.attachment != null && message.text.isNotEmpty) const SizedBox(height: 4),
          if (message.text.isNotEmpty || message.attachment == null) _bubble(maxWidth),
        ],
        if (message.reactions.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: _reactions()),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (message.edited) ...[
              Text(
                tx(en: 'edited', pt: 'editada', es: 'editado'),
                style: TextStyle(color: AppColors.textSecondary, fontSize: 11, fontStyle: FontStyle.italic),
              ),
              const SizedBox(width: 6),
            ],
            Text(ChatTime.clock(message.sentAt), style: TextStyle(color: AppColors.textSecondary, fontSize: 11)),
            if (widget.showStatus) ...[const SizedBox(width: 4), _StatusIcon(status: widget.photos == null ? message.status : groupStatus(widget.photos!))],
          ],
        ),
      ],
    );
    final hoverVisible = !_touch && (_hovering || _reactionPill);
    final row = Row(
      mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
      mainAxisSize: widget.compact ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!mine && widget.avatar) ...[AppAvatar(photo: widget.senderPhoto, name: widget.senderName, radius: 16), const SizedBox(width: 8)],
        if (mine && !widget.compact) Visibility.maintain(visible: hoverVisible, child: _hoverActions()),
        Flexible(
          child: widget.compact
              ? Stack(
                  children: [
                    content,
                    if (!_touch)
                      Positioned(
                        top: 0,
                        left: mine ? 0 : null,
                        right: mine ? null : 0,
                        child: Visibility.maintain(visible: hoverVisible, child: _hoverActions()),
                      ),
                  ],
                )
              : content,
        ),
        if (!mine && !widget.compact) Visibility.maintain(visible: hoverVisible, child: _hoverActions()),
        if (mine && widget.avatar) ...[
          const SizedBox(width: 8),
          AppAvatar(photo: widget.senderPhoto, name: widget.senderName, radius: 16, backgroundColor: AppColors.neonCyan),
        ],
      ],
    );
    final body = Listener(
      onPointerDown: (event) => _pressedImage.settle(event.pointer),
      child: CopyImageHost(
        pressed: _pressedImage,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovering = true),
          onExit: (_) => setState(() => _hovering = false),
          child: GestureDetector(
            onSecondaryTapDown: (details) => _contextMenu(details.globalPosition),
            onLongPress: _touch ? _mobileSheet : null,
            child: SwipeToReply(
              onReply: _actions.onReply,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: widget.spacing / 2),
                decoration: BoxDecoration(
                  color: widget.highlighted ? AppColors.neonCyan.withValues(alpha: 0.10) : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: widget.highlighted ? Border.all(color: AppColors.neonCyan.withValues(alpha: 0.6)) : null,
                ),
                child: row,
              ),
            ),
          ),
        ),
      ),
    );
    return dateHeader == null ? body : Column(children: [dateHeader, body]);
  }
}

class _StatusIcon extends StatelessWidget {
  const _StatusIcon({required this.status});

  final DeliveryStatus status;

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = switch (status) {
      DeliveryStatus.pending => (Icons.schedule, AppColors.textMuted, tx(en: 'Sending', pt: 'Enviando', es: 'Enviando')),
      DeliveryStatus.sent => (Icons.done, AppColors.textMuted, tx(en: 'Sent', pt: 'Enviada', es: 'Enviada')),
      DeliveryStatus.delivered => (Icons.done_all, AppColors.textMuted, tx(en: 'Delivered', pt: 'Entregue', es: 'Entregada')),
      DeliveryStatus.read => (Icons.done_all, AppColors.neonCyan, tx(en: 'Read', pt: 'Lida', es: 'Leída')),
      DeliveryStatus.failed => (Icons.error_outline, AppColors.neonRed, tx(en: 'Not sent', pt: 'Não enviada', es: 'No enviada')),
    };
    return Semantics(
      label: label,
      child: ExcludeSemantics(child: Icon(icon, size: 14, color: color)),
    );
  }
}
