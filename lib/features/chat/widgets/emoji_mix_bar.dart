import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../models/attachment.dart';
import '../providers/chat_providers.dart';
import '../services/emoji_kitchen.dart';
import '../services/media_service.dart';
import 'builtin_stickers.dart';
import 'emoji_mix.dart';
import 'expressive_panel.dart';

Future<Attachment> kitchenAttachment(WidgetRef ref, KitchenMix mix) async {
  final bytes = await EmojiKitchen.instance.download(mix.url);
  final prepared = await PreparedFile.prepare(bytes, 'emoji_mix.png', asImage: true);
  if (prepared.kind != AttachmentKind.image) throw const MediaException('ERR_MEDIA_TAMPERED');
  return ref.read(mediaServiceProvider).upload(prepared);
}

class EmojiMixBar extends ConsumerWidget {
  const EmojiMixBar({super.key, required this.text, required this.onPick});

  final String text;
  final ValueChanged<StickerPick> onPick;

  static const _favorites = ['❤️', '😂', '😍', '🔥', '😭', '🥺', '😎', '🤔', '💀', '✨', '🥳', '👻', '😡', '🤑', '😴'];

  static List<String>? emojisIn(String text) {
    final parts = [
      for (final part in text.characters)
        if (part.trim().isNotEmpty) part,
    ];
    if (parts.isEmpty || parts.length > 2) return null;
    final kitchen = EmojiKitchen.instance;
    if (!parts.every((part) => kitchen.knows(part) || EmojiMix.knows(part))) return null;
    return parts;
  }

  static List<StickerPick> picks(List<String> emojis, {required bool google}) {
    final kitchen = EmojiKitchen.instance;
    final result = <StickerPick>[];
    final seen = <String>{};
    void own(String a, String b) {
      final id = EmojiMix.idFor(a, b);
      final key = id == null ? null : EmojiMix.sticker(id)?.picture;
      if (id != null && key != null && seen.add(key)) result.add(BuiltinPick(id));
    }

    if (emojis.length == 2) {
      final (a, b) = (emojis[0], emojis[1]);
      if (google) {
        if (kitchen.mix(a, b) case final mix?) result.add(KitchenPick(mix));
      }
      own(a, b);
      own(b, a);
      return result;
    }
    final emoji = emojis.single;
    if (google) result.addAll([for (final mix in kitchen.partners(emoji, _favorites)) KitchenPick(mix)]);
    for (final partner in [..._favorites, ...EmojiMix.emojis]) {
      if (seen.length >= 8) break;
      if (partner != emoji) own(emoji, partner);
    }
    return result;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final emojis = emojisIn(text);
    if (emojis == null) return const SizedBox.shrink();
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final google = ref.watch(appPreferencesProvider).googleEmojiMix(userId);
    return ValueListenableBuilder(
      valueListenable: EmojiKitchen.instance.ready,
      builder: (context, _, _) {
        final options = picks(emojis, google: google);
        if (options.isEmpty) return const SizedBox.shrink();
        return Container(
          key: const ValueKey('emoji_mix_bar'),
          height: 76,
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: options.length,
            separatorBuilder: (_, _) => const SizedBox(width: 4),
            itemBuilder: (context, index) {
              final option = options[index];
              return Tooltip(
                message: switch (option) {
                  KitchenPick(:final mix) => tx(
                    en: 'Mix ${mix.left} + ${mix.right}',
                    pt: 'Mistura ${mix.left} + ${mix.right}',
                    es: 'Mezcla ${mix.left} + ${mix.right}',
                  ),
                  BuiltinPick(:final id) => builtinSticker(id)?.name ?? '',
                  SavedPick() => '',
                },
                child: InkWell(
                  key: ValueKey('emoji_mix_$index'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onPick(option),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: SizedBox.square(dimension: 64, child: _preview(option)),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _preview(StickerPick option) => switch (option) {
    KitchenPick(:final mix) => Image.network(
      mix.url.toString(),
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => Icon(Icons.cloud_off_rounded, color: AppColors.textMuted),
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : const Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))),
    ),
    BuiltinPick(:final id) => switch (builtinSticker(id)) {
      final sticker? => BuiltinStickerArt(sticker: sticker, size: 64),
      null => const SizedBox.shrink(),
    },
    SavedPick() => const SizedBox.shrink(),
  };
}
