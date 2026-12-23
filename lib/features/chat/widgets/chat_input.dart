import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../../../core/i18n/translations.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../models/chat_message.dart';
import '../providers/chat_providers.dart';
import '../services/emoji_shortcuts.dart';
import '../services/gif_service.dart';
import '../services/gallery_source.dart';
import '../services/media_service.dart';
import '../services/photo_shrink.dart';
import '../services/voice_recorder.dart';
import '../../../core/audio/media_effects.dart';
import '../../../core/audio/voice_effects.dart';
import '../services/emoji_kitchen.dart';
import 'attach_sheet.dart';
import 'attachments.dart';
import 'chat_area.dart';
import 'emoji_mix_bar.dart';
import 'expressive_flyout.dart';
import 'expressive_panel.dart';
import 'voice_note.dart';

class ChatInput extends ConsumerStatefulWidget {
  const ChatInput({
    super.key,
    required this.peerId,
    required this.onSend,
    this.onSendFiles,
    this.onSendPicked,
    this.onWarm,
    this.onKeepWarm,
    this.replyTo,
    this.replyName = '',
    this.editing,
    this.onCancelComposer,
    this.onSendContent,
    this.onSendGif,
    this.onSendSticker,
    this.allowViewOnce = true,
    this.allowActivity = false,
  });

  final String peerId;
  final void Function(String text, bool viewOnce) onSend;
  final Future<void> Function(List<PreparedFile> files, String caption, bool viewOnce)? onSendFiles;
  final void Function(List<XFile> files, {required bool document, required String caption, required bool viewOnce, required MediaQuality quality})?
  onSendPicked;
  final void Function(XFile file, MediaQuality quality)? onWarm;
  final void Function(Iterable<String> paths, MediaQuality quality)? onKeepWarm;
  final ChatMessage? replyTo;
  final String replyName;
  final ChatMessage? editing;
  final VoidCallback? onCancelComposer;
  final ValueChanged<AttachmentSource>? onSendContent;
  final Future<void> Function(GifResult gif)? onSendGif;
  final Future<void> Function(StickerPick sticker)? onSendSticker;
  final bool allowViewOnce;
  final bool allowActivity;

  @override
  ConsumerState<ChatInput> createState() => _ChatInputState();
}

class _ChatInputState extends ConsumerState<ChatInput> {
  late final _controller = TextEditingController(text: ref.read(draftsProvider)[widget.peerId] ?? '');
  final _focus = FocusNode();
  final _attachButton = GlobalKey();
  bool _emojis = false;
  String _mixText = '';
  bool _uploading = false;
  List<EmojiCandidate> _emojiCandidates = const [];
  VoiceRecorder? _recorder;
  VoiceEffect _voiceEffect = VoiceEffect.none;
  bool _applyingEffect = false;
  Timer? _ticker;

  bool get _recording => _recorder?.recording ?? false;

  bool _viewOnce = false;

  bool? _hdChoice;

  bool get _hd {
    final choice = _hdChoice;
    if (choice != null) return choice;
    final userId = ref.read(authControllerProvider).session?.userId ?? '';
    return MediaQuality.fromString(ref.read(appPreferencesProvider).mediaSendQuality(userId)) == MediaQuality.original;
  }

  MediaQuality get _quality => _hd ? MediaQuality.original : MediaQuality.compact;

  bool? get _hdOffer => widget.onSendPicked == null ? null : _hd;

  bool _takeViewOnce() {
    final value = _viewOnce;
    if (value) setState(() => _viewOnce = false);
    return value;
  }

  Future<void> _upload(List<PreparedFile> files, String caption) async {
    final send = widget.onSendFiles;
    final viewOnce = _takeViewOnce();
    if (send == null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _uploading = true);
    try {
      await send(files, caption, viewOnce);
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _startRecording() async {
    final messenger = ScaffoldMessenger.of(context);
    final recorder = _recorder ??= VoiceRecorder();
    final RecorderFailure? failure;
    try {
      failure = await recorder.start();
    } on Exception {
      messenger.showSnackBar(SnackBar(content: Text(_recorderMessage(RecorderFailure.unsupported)), backgroundColor: AppColors.neonRed));
      return;
    }
    if (failure != null) {
      messenger.showSnackBar(SnackBar(content: Text(_recorderMessage(failure)), backgroundColor: AppColors.neonRed));
      return;
    }
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      if (recorder.elapsed >= VoiceRecorder.maxDuration) {
        _finishRecording();
      } else {
        setState(() {});
      }
    });
    if (mounted) setState(() {});
  }

  static String _recorderMessage(RecorderFailure failure) => switch (failure) {
    RecorderFailure.permission => tx(
      en: 'Allow microphone access to record voice messages.',
      pt: 'Permita o acesso ao microfone para gravar mensagens de voz.',
      es: 'Permite el acceso al micrófono para grabar mensajes de voz.',
    ),
    RecorderFailure.unsupported => tx(
      en: 'Voice recording is not available on this device.',
      pt: 'A gravação de voz não está disponível neste aparelho.',
      es: 'La grabación de voz no está disponible en este dispositivo.',
    ),
  };

  Future<void> _finishRecording() async {
    _ticker?.cancel();
    var file = await _recorder?.stop();
    if (file != null && _voiceEffect != VoiceEffect.none) {
      if (mounted) setState(() => _applyingEffect = true);
      try {
        final bytes = await VoiceEffects.applyToWav(file.bytes, _voiceEffect);
        final rate = Wav.decode(bytes)?.sampleRate ?? 16000;
        file = PreparedFile(
          bytes: bytes,
          name: file.name,
          mime: file.mime,
          kind: file.kind,
          durationMs: ((bytes.length - 44) / 2 / rate * 1000).round(),
          waveform: file.waveform,
        );
      } finally {
        if (mounted) setState(() => _applyingEffect = false);
      }
    }
    if (mounted) setState(() {});
    if (file != null && mounted) await _upload([file], '');
  }

  Future<void> _pickVoiceEffect(BuildContext anchor) async {
    final box = anchor.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
    final chosen = await showMenu<VoiceEffect>(
      context: context,
      color: AppColors.dialogBackground,
      position: RelativeRect.fromLTRB(origin.dx, origin.dy - 8, overlay.size.width - origin.dx - box.size.width, overlay.size.height - origin.dy),
      items: [
        for (final effect in VoiceEffect.values)
          PopupMenuItem(
            key: ValueKey('voice_effect_${effect.name}'),
            value: effect,
            child: Row(
              children: [
                Icon(effect.icon, size: 18, color: effect == _voiceEffect ? AppColors.neonCyan : AppColors.textSecondary),
                const SizedBox(width: 10),
                Text(
                  effect.label,
                  style: TextStyle(
                    color: effect == _voiceEffect ? AppColors.neonCyan : AppColors.textPrimary,
                    fontWeight: effect == _voiceEffect ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (chosen != null && mounted) setState(() => _voiceEffect = chosen);
  }

  Future<void> _cancelRecording() async {
    _ticker?.cancel();
    await _recorder?.cancel();
    if (mounted) setState(() {});
  }

  Future<void> _attach() async {
    if (widget.onSendFiles == null || _uploading) return;
    final sendPicked = widget.onSendPicked;
    final quality = _quality;
    final once = _viewOnce;
    final AttachmentSource? source;
    if (attachSheetPreferred) {
      final pick = await AttachSheet.open(
        context,
        source: SystemGallerySource(),
        viewOnce: _viewOnce,
        allowViewOnce: widget.allowViewOnce,
        allowActivity: widget.allowActivity,
        hd: _hdOffer,
        onSelected: widget.onSendPicked == null || widget.onWarm == null ? null : (file) => widget.onWarm!(XFile(file.path), _quality),
      );
      widget.onKeepWarm?.call([...?pick?.files.map((file) => file.path)], mounted ? _quality : quality);
      if (pick == null) return;
      if (!mounted) {
        if (pick.files.isNotEmpty) {
          sendPicked?.call([for (final file in pick.files) XFile(file.path)], document: false, caption: '', viewOnce: once, quality: quality);
        }
        return;
      }
      if (pick.files.isNotEmpty) {
        await _sendPicked([for (final file in pick.files) XFile(file.path)]);
        return;
      }
      source = pick.source;
    } else {
      source = await showAttachmentMenu(
        context,
        _attachButton,
        viewOnce: _viewOnce,
        allowViewOnce: widget.allowViewOnce,
        allowActivity: widget.allowActivity,
        hd: _hdOffer,
      );
    }
    if (source == null || !mounted) return;
    if (source == AttachmentSource.viewOnce) {
      setState(() => _viewOnce = !_viewOnce);
      _focus.requestFocus();
      return;
    }
    if (source == AttachmentSource.quality) {
      setState(() => _hdChoice = !_hd);
      _focus.requestFocus();
      return;
    }
    if (source == AttachmentSource.contact || source == AttachmentSource.location || source == AttachmentSource.poll || source == AttachmentSource.activity) {
      widget.onSendContent?.call(source);
      return;
    }
    if (widget.onSendPicked != null) {
      final picked = await pickAttachmentFiles(context, source);
      if (picked.isEmpty) return;
      final document = source == AttachmentSource.document;
      if (mounted) {
        _dispatch(picked, document: document);
      } else {
        sendPicked?.call(picked, document: document, caption: '', viewOnce: once, quality: quality);
      }
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final List<PreparedFile> files;
    try {
      files = await pickAttachments(context, source);
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
      return;
    }
    if (files.isEmpty || !mounted) return;
    final caption = _controller.text.trim();
    _controller.clear();
    await _upload(files, caption);
  }

  void _dispatch(List<XFile> picked, {required bool document}) {
    final send = widget.onSendPicked;
    if (send == null) return;
    final caption = _controller.text.trim();
    _controller.clear();
    final quality = _quality;
    final viewOnce = _takeViewOnce();
    setState(() => _hdChoice = null);
    send(picked, document: document, caption: caption, viewOnce: viewOnce, quality: quality);
  }

  Future<void> _sendPicked(List<XFile> picked) async {
    if (widget.onSendPicked != null) {
      _dispatch(picked, document: false);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final List<PreparedFile> files;
    try {
      files = await prepareAttachments(picked);
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(mediaError(error)), backgroundColor: AppColors.neonRed));
      return;
    }
    if (files.isEmpty || !mounted) return;
    final caption = _controller.text.trim();
    _controller.clear();
    await _upload(files, caption);
  }

  String _draftBeforeEdit = '';

  @override
  void initState() {
    super.initState();
    unawaited(mediaEffectsAvailable());
    _controller.addListener(_handleInputChanged);
    unawaited(EmojiKitchen.instance.load());
  }

  void _handleInputChanged() {
    final currentText = _controller.text;
    if (widget.editing == null) ref.read(draftsProvider.notifier).set(widget.peerId, currentText);

    if (currentText.contains(':')) {
      final processed = EmojiShortcuts.process(_controller.value);
      if (processed.text != currentText) {
        _controller.value = processed;
        return;
      }
      final candidates = EmojiShortcuts.findCandidates(_controller.value);
      if (_emojiCandidates.length != candidates.length || !listEquals(_emojiCandidates.map((c) => c.name).toList(), candidates.map((c) => c.name).toList())) {
        setState(() => _emojiCandidates = candidates);
      }
    } else if (_emojiCandidates.isNotEmpty) {
      setState(() => _emojiCandidates = const []);
    }
  }

  @override
  void didUpdateWidget(ChatInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    final editing = widget.editing;
    if (editing != null && editing.id != oldWidget.editing?.id) {
      if (oldWidget.editing == null) _draftBeforeEdit = _controller.text;
      _setText(editing.text);
    } else if (editing == null && oldWidget.editing != null) {
      _setText(_draftBeforeEdit);
    }
    if ((editing != null && editing.id != oldWidget.editing?.id) || (widget.replyTo != null && widget.replyTo?.id != oldWidget.replyTo?.id)) {
      _focus.requestFocus();
    }
  }

  void _setText(String text) => _controller.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  Widget _composerBar() {
    final editing = widget.editing;
    final reply = widget.replyTo;
    if (editing == null && reply == null) return const SizedBox.shrink();
    final title = editing != null
        ? tx(en: 'Editing message', pt: 'Editando mensagem', es: 'Editando mensaje')
        : tx(en: 'Replying to ${widget.replyName}', pt: 'Respondendo a ${widget.replyName}', es: 'Respondiendo a ${widget.replyName}');
    final snippet = (editing ?? reply)!.preview.replaceAll('\n', ' ');
    return Container(
      key: const ValueKey('composer_bar'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.chatBackground,
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: AppColors.neonCyan, width: 4)),
      ),
      child: Row(
        children: [
          Icon(editing != null ? Icons.edit_outlined : Icons.reply_rounded, color: AppColors.neonCyan, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(color: AppColors.neonCyan, fontSize: 12, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Text(
                  snippet,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.ink(0.7), fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('composer_cancel'),
            tooltip: tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
            icon: Icon(Icons.close, color: AppColors.ink(0.54), size: 18),
            onPressed: widget.onCancelComposer,
          ),
        ],
      ),
    );
  }

  Widget _emojiSuggestionsBar() {
    if (_emojiCandidates.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('chat_emoji_suggestions'),
      height: 42,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _emojiCandidates.length,
        separatorBuilder: (_, _) => const SizedBox(width: 4),
        itemBuilder: (context, index) {
          final candidate = _emojiCandidates[index];
          return InkWell(
            key: ValueKey('emoji_candidate_${candidate.name}'),
            borderRadius: BorderRadius.circular(6),
            onTap: () {
              _controller.value = EmojiShortcuts.applyCandidate(_controller.value, candidate);
              setState(() => _emojiCandidates = const []);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(candidate.emoji, style: const TextStyle(fontSize: 18)),
                  const SizedBox(width: 4),
                  Text(':${candidate.name}:', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    unawaited(_recorder?.dispose());
    _controller.removeListener(_handleInputChanged);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    widget.onSend(text, _takeViewOnce());
    _focus.requestFocus();
  }

  List<Widget> _recordingRow() {
    final elapsed = _recorder?.elapsed ?? Duration.zero;
    return [
      IconButton(
        key: const ValueKey('chat_record_cancel'),
        tooltip: tx(en: 'Delete', pt: 'Apagar', es: 'Eliminar'),
        onPressed: _cancelRecording,
        icon: const Icon(Icons.delete, color: Colors.redAccent),
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            children: [
              AnimatedOpacity(
                opacity: elapsed.inSeconds.isEven ? 1 : 0,
                duration: const Duration(milliseconds: 500),
                child: const Icon(Icons.circle, color: Colors.redAccent, size: 12),
              ),
              const SizedBox(width: 10),
              Text(
                formatClock(elapsed),
                key: const ValueKey('chat_record_timer'),
                style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  _applyingEffect
                      ? tx(en: 'Applying effect…', pt: 'Aplicando efeito…', es: 'Aplicando efecto…')
                      : _voiceEffect == VoiceEffect.none
                      ? tx(en: 'Recording…', pt: 'Gravando…', es: 'Grabando…')
                      : '${tx(en: 'Recording', pt: 'Gravando', es: 'Grabando')} · ${_voiceEffect.label}',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
      Builder(
        builder: (anchor) => IconButton(
          key: const ValueKey('chat_record_effect'),
          tooltip: tx(en: 'Voice effect', pt: 'Efeito de voz', es: 'Efecto de voz'),
          onPressed: () => _pickVoiceEffect(anchor),
          icon: Icon(_voiceEffect.icon, color: _voiceEffect == VoiceEffect.none ? AppColors.textMuted : AppColors.neonCyan, size: 22),
        ),
      ),
      IconButton(
        key: const ValueKey('chat_record_send'),
        tooltip: tx(en: 'Send', pt: 'Enviar', es: 'Enviar'),
        onPressed: _finishRecording,
        icon: Icon(Icons.send, color: AppColors.neonCyan, size: 24),
      ),
    ];
  }

  void _backspace() {
    final selection = _controller.selection;
    final text = _controller.text;
    if (selection.isValid && !selection.isCollapsed) {
      _controller.value = TextEditingValue(
        text: text.replaceRange(selection.start, selection.end, ''),
        selection: TextSelection.collapsed(offset: selection.start),
      );
      return;
    }
    final end = selection.isValid ? selection.end : text.length;
    if (end == 0) return;
    final start = end - text.substring(0, end).characters.last.length;
    _controller.value = TextEditingValue(
      text: text.replaceRange(start, end, ''),
      selection: TextSelection.collapsed(offset: start),
    );
  }

  void _sendMix(StickerPick pick) {
    _mixText = _controller.text;
    _controller.clear();
    _expressive(() => widget.onSendSticker!(pick));
  }

  Future<void> _expressive(Future<void> Function() send) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _uploading = true);
    try {
      await send();
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(stickerError(error)), backgroundColor: AppColors.neonRed));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _insert(String emoji) {
    final selection = _controller.selection;
    final start = selection.isValid ? selection.start : _controller.text.length;
    final end = selection.isValid ? selection.end : _controller.text.length;
    _controller.value = TextEditingValue(
      text: _controller.text.replaceRange(start, end, emoji),
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final sendWithEnter = ref.watch(appPreferencesProvider).sendWithEnter(userId);
    final isDesktop = MediaQuery.sizeOf(context).width >= 700;
    return Container(
      padding: const EdgeInsets.all(16),
      color: AppColors.mainBackground,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_emojis && !isDesktop)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ExpressivePanel(
                height: 320,
                onEmoji: _insert,
                onBackspace: _backspace,
                onGif: widget.onSendGif == null ? null : (gif) => _expressive(() => widget.onSendGif!(gif)),
                onSticker: widget.onSendSticker == null ? null : (sticker) => _expressive(() => widget.onSendSticker!(sticker)),
              ),
            ),
          _emojiSuggestionsBar(),
          if (widget.onSendSticker != null && widget.editing == null)
            ValueListenableBuilder(
              valueListenable: _controller,
              builder: (context, value, _) {
                if (value.text.isNotEmpty) _mixText = '';
                return EmojiMixBar(text: value.text.isEmpty ? _mixText : value.text, onPick: _sendMix);
              },
            ),
          _composerBar(),
          if (_uploading)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neonCyan)),
                  const SizedBox(width: 10),
                  Text(
                    tx(en: 'Encrypting and sending…', pt: 'Criptografando e enviando…', es: 'Cifrando y enviando…'),
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                ],
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: AppColors.bubbleFriend,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _viewOnce ? AppColors.neonCyan : Colors.transparent, width: 1.5),
            ),
            child: Row(
              children: [
                if (_recording)
                  ..._recordingRow()
                else ...[
                  if (widget.onSendFiles != null)
                    IconButton(
                      key: _attachButton,
                      tooltip: tx(en: 'Attach...', pt: 'Anexar...', es: 'Adjuntar...'),
                      onPressed: _uploading ? null : _attach,
                      icon: Badge(
                        key: const ValueKey('attach_hd_badge'),
                        isLabelVisible: widget.onSendPicked != null && _hd,
                        backgroundColor: const Color(0xFF00BFA5),
                        label: const Text('HD', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800)),
                        child: Icon(Icons.add_circle, color: AppColors.textMuted),
                      ),
                    )
                  else
                    const SizedBox(width: 8),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Focus(
                        onKeyEvent: (node, event) {
                          if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape && _emojis) {
                            setState(() => _emojis = false);
                            return KeyEventResult.handled;
                          }
                          if (event is KeyDownEvent &&
                              event.logicalKey == LogicalKeyboardKey.escape &&
                              widget.onCancelComposer != null &&
                              (widget.editing != null || widget.replyTo != null)) {
                            widget.onCancelComposer!();
                            return KeyEventResult.handled;
                          }
                          if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.enter) return KeyEventResult.ignored;
                          if (HardwareKeyboard.instance.isShiftPressed || !sendWithEnter) return KeyEventResult.ignored;
                          _submit();
                          return KeyEventResult.handled;
                        },
                        child: TextField(
                          key: const ValueKey('chat_input'),
                          controller: _controller,
                          focusNode: _focus,
                          autofocus: MediaQuery.sizeOf(context).width >= ChatArea.desktopBreakpoint,
                          minLines: 1,
                          maxLines: 5,
                          keyboardType: TextInputType.multiline,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.newline,
                          style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
                          decoration: InputDecoration(
                            hintText: tx(en: 'Send secure message...', pt: 'Enviar mensagem segura...', es: 'Enviar mensaje seguro...'),
                            hintMaxLines: 1,
                            hintStyle: TextStyle(color: AppColors.textSecondary, overflow: TextOverflow.ellipsis),
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: _controller,
                    builder: (context, _) {
                      final ready = _controller.text.trim().isNotEmpty;
                      if (!ready && widget.onSendFiles != null) {
                        return IconButton(
                          key: const ValueKey('chat_record'),
                          tooltip: tx(en: 'Record voice message', pt: 'Gravar mensagem de voz', es: 'Grabar mensaje de voz'),
                          onPressed: _uploading ? null : _startRecording,
                          icon: Icon(Icons.mic, color: AppColors.textMuted, size: 24),
                        );
                      }
                      return IconButton(
                        key: const ValueKey('chat_send'),
                        tooltip: tx(en: 'Send', pt: 'Enviar', es: 'Enviar'),
                        onPressed: ready ? _submit : null,
                        icon: Icon(Icons.send, color: ready ? AppColors.neonCyan : AppColors.textMuted, size: 24),
                      );
                    },
                  ),
                  if (_viewOnce)
                    IconButton(
                      key: const ValueKey('chat_leave_view_once'),
                      tooltip: tx(en: 'Leave one-time view', pt: 'Sair da visualização única', es: 'Salir de la visualización única'),
                      onPressed: () => setState(() => _viewOnce = false),
                      icon: Icon(Icons.close_rounded, color: AppColors.neonCyan, size: 20),
                    ),
                  ExpressiveFlyout(
                    open: _emojis && isDesktop,
                    onDismiss: () => setState(() => _emojis = false),
                    onEmoji: _insert,
                    onBackspace: _backspace,
                    onGif: widget.onSendGif == null ? null : (gif) => _expressive(() => widget.onSendGif!(gif)),
                    onSticker: widget.onSendSticker == null ? null : (sticker) => _expressive(() => widget.onSendSticker!(sticker)),
                    child: IconButton(
                      key: const ValueKey('chat_emojis'),
                      tooltip: tx(en: 'Emojis', pt: 'Emojis', es: 'Emojis'),
                      onPressed: () => setState(() => _emojis = !_emojis),
                      icon: Icon(Icons.emoji_emotions, color: _emojis ? AppColors.neonCyan : AppColors.textMuted, size: 22),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
