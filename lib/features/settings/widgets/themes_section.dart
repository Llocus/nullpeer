import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../chat/models/contact.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/widgets/attachments.dart';
import '../../chat/widgets/chat_backdrop.dart';
import '../../chat/widgets/media_player_card.dart';
import '../../chat/widgets/voice_note.dart';
import '../providers/appearance_provider.dart';

Future<String?> pickBackgroundImage() async {
  final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2400, maxHeight: 2400, imageQuality: 88);
  if (file == null) return null;
  if (kIsWeb) return 'file:${file.path}';
  final folder = Directory('${(await getApplicationSupportDirectory()).path}/backgrounds');
  await folder.create(recursive: true);
  final bytes = await file.readAsBytes();
  final name = '${sha256.convert(bytes)}${file.name.contains('.') ? file.name.substring(file.name.lastIndexOf('.')).toLowerCase() : '.jpg'}';
  final target = File('${folder.path}/$name');
  if (!await target.exists()) await target.writeAsBytes(bytes, flush: true);
  return 'file:${target.path}';
}

class _Header extends StatelessWidget {
  const _Header(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8, top: 14),
    child: Text(
      title,
      style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.8),
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Material(
      color: AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.border.withValues(alpha: 0.8), width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );
}

class _Selectable extends StatelessWidget {
  const _Selectable({super.key, required this.selected, required this.onTap, required this.child, this.label});

  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final String? label;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? AppColors.neonCyan : Colors.transparent, width: 2),
        ),
        child: child,
      ),
    ),
  );
}

class _PaletteCard extends StatelessWidget {
  const _PaletteCard({required this.palette, required this.accent});

  final AppPalette palette;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final tint = palette.isLight ? Color.lerp(accent, Colors.black, 0.32)! : accent;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 112,
          height: 72,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: palette.chatBackground,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: palette.border),
          ),
          child: Row(
            children: [
              Container(width: 22, color: palette.sidePanel),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          width: 46,
                          height: 12,
                          decoration: BoxDecoration(color: palette.bubbleFriend, borderRadius: BorderRadius.circular(6)),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          width: 40,
                          height: 12,
                          decoration: BoxDecoration(
                            color: tint.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: tint.withValues(alpha: 0.6)),
                          ),
                        ),
                      ),
                      Container(
                        height: 8,
                        decoration: BoxDecoration(color: palette.searchField, borderRadius: BorderRadius.circular(4)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          palette.label,
          style: TextStyle(color: AppColors.textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class BackdropPicker extends StatelessWidget {
  const BackdropPicker({super.key, required this.selected, required this.onSelected, this.allowInherit = false});

  final String? selected;
  final ValueChanged<String?> onSelected;
  final bool allowInherit;

  Widget _tile(String keyName, String label, bool active, VoidCallback onTap, Widget art) => _Selectable(
    key: ValueKey('theme_background_$keyName'),
    selected: active,
    label: label,
    onTap: onTap,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(width: 72, height: 96, child: art),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: 76,
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final custom = selected != null && ChatBackdrops.isFile(selected!);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (allowInherit)
          _tile(
            'default',
            tx(en: 'App default', pt: 'Padrão do app', es: 'Predeterminado'),
            selected == null,
            () => onSelected(null),
            ColoredBox(
              color: AppColors.chatBackground,
              child: Icon(Icons.settings_backup_restore_rounded, color: AppColors.textMuted),
            ),
          ),
        for (final id in ChatBackdrops.presets)
          _tile(
            id,
            ChatBackdrops.label(id),
            selected == id,
            () => onSelected(id),
            id == 'none'
                ? ColoredBox(
                    color: AppColors.chatBackground,
                    child: Icon(Icons.block_rounded, color: AppColors.textMuted),
                  )
                : BackdropArt(id: id),
          ),
        if (custom) _tile('custom', ChatBackdrops.label(selected!), true, () {}, BackdropArt(id: selected!)),
        _tile(
          'pick',
          tx(en: 'Choose photo', pt: 'Escolher foto', es: 'Elegir foto'),
          false,
          () async {
            final picked = await pickBackgroundImage();
            if (picked != null) onSelected(picked);
          },
          ColoredBox(
            color: AppColors.surface,
            child: Icon(Icons.add_photo_alternate_outlined, color: AppColors.neonCyan, size: 28),
          ),
        ),
      ],
    );
  }
}

class _FontChoice extends StatelessWidget {
  const _FontChoice({super.key, required this.font, required this.selected, required this.onTap});

  final AppFont? font;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Selectable(
    selected: selected,
    onTap: onTap,
    label: font?.label,
    child: Container(
      width: 104,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10)),
      child: Column(
        children: [
          Text(
            font == null ? '—' : 'Aa',
            style: TextStyle(color: AppColors.textPrimary, fontSize: 24 * (font?.scale ?? 1), fontFamily: font?.family),
          ),
          const SizedBox(height: 2),
          Text(
            font?.label ?? tx(en: 'App default', pt: 'Padrão do app', es: 'Predeterminado'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11, fontFamily: font?.family),
          ),
        ],
      ),
    ),
  );
}

class FontPicker extends StatelessWidget {
  const FontPicker({super.key, required this.selected, required this.onSelected, this.allowInherit = false});

  final AppFont? selected;
  final ValueChanged<AppFont?> onSelected;
  final bool allowInherit;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      if (allowInherit) _FontChoice(key: const ValueKey('theme_font_default'), font: null, selected: selected == null, onTap: () => onSelected(null)),
      for (final font in AppFont.values)
        _FontChoice(key: ValueKey('theme_font_${font.name}'), font: font, selected: selected == font, onTap: () => onSelected(font)),
    ],
  );
}

class ColorDots extends StatelessWidget {
  const ColorDots({super.key, required this.selected, required this.onSelected, this.allowInherit = false, this.prefix = 'theme_accent'});

  final Color? selected;
  final ValueChanged<Color?> onSelected;
  final bool allowInherit;
  final String prefix;

  Widget _dot(String name, String label, Color? color, bool active, VoidCallback onTap) => Tooltip(
    message: label,
    child: Semantics(
      button: true,
      selected: active,
      label: label,
      child: InkWell(
        key: ValueKey('${prefix}_$name'),
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 40,
          height: 40,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: active ? AppColors.textPrimary : Colors.transparent, width: 2),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color ?? AppColors.surface,
              border: color == null ? Border.all(color: AppColors.border) : null,
              boxShadow: color == null ? null : [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 8)],
            ),
            child: color == null ? Icon(Icons.settings_backup_restore_rounded, size: 16, color: AppColors.textMuted) : null,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      if (allowInherit) _dot('default', tx(en: 'App default', pt: 'Padrão do app', es: 'Predeterminado'), null, selected == null, () => onSelected(null)),
      for (final option in AccentColorOption.values)
        _dot(option.name, option.label, option.color, selected?.toARGB32() == option.color.toARGB32(), () => onSelected(option.color)),
      Builder(builder: (context) => _custom(context)),
    ],
  );

  bool get _isCustom => selected != null && !AccentColorOption.values.any((option) => option.color.toARGB32() == selected!.toARGB32());

  Widget _custom(BuildContext context) {
    final label = tx(en: 'Pick any color', pt: 'Escolher qualquer cor', es: 'Elegir cualquier color');
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: _isCustom,
        label: label,
        child: InkWell(
          key: ValueKey('${prefix}_custom'),
          customBorder: const CircleBorder(),
          onTap: () async {
            final color = await showRgbColorDialog(context, selected ?? AppColors.accent);
            if (color != null) onSelected(color);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 40,
            height: 40,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: _isCustom ? AppColors.textPrimary : Colors.transparent, width: 2),
            ),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: SweepGradient(
                  colors: [
                    Color(0xFFFF5252),
                    Color(0xFFFFEA00),
                    Color(0xFF00E676),
                    Color(0xFF00E5FF),
                    Color(0xFF3D8BFF),
                    Color(0xFFB388FF),
                    Color(0xFFFF4FA3),
                    Color(0xFFFF5252),
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, color: _isCustom ? selected : AppColors.surface),
                  child: _isCustom ? null : Icon(Icons.add_rounded, size: 14, color: AppColors.textPrimary),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<Color?> showRgbColorDialog(BuildContext context, Color initial) => showDialog<Color>(
  context: context,
  builder: (context) => _RgbColorDialog(initial: initial),
);

class _RgbColorDialog extends StatefulWidget {
  const _RgbColorDialog({required this.initial});

  final Color initial;

  @override
  State<_RgbColorDialog> createState() => _RgbColorDialogState();
}

class _RgbColorDialogState extends State<_RgbColorDialog> {
  late int _red = (widget.initial.r * 255).round();
  late int _green = (widget.initial.g * 255).round();
  late int _blue = (widget.initial.b * 255).round();
  late final _hex = TextEditingController(text: _hexOf(_color));

  Color get _color => Color.fromARGB(255, _red, _green, _blue);

  static String _hexOf(Color color) => (color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _set({int? red, int? green, int? blue}) {
    setState(() {
      _red = red ?? _red;
      _green = green ?? _green;
      _blue = blue ?? _blue;
    });
    _hex.text = _hexOf(_color);
  }

  void _typed(String text) {
    final clean = text.replaceAll('#', '').trim();
    if (clean.length != 6) return;
    final value = int.tryParse(clean, radix: 16);
    if (value == null) return;
    setState(() {
      _red = (value >> 16) & 0xFF;
      _green = (value >> 8) & 0xFF;
      _blue = value & 0xFF;
    });
  }

  Widget _channel(String name, String label, int value, Color tint, ValueChanged<int> onChanged) => Row(
    children: [
      SizedBox(
        width: 22,
        child: Text(
          label,
          style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w700),
        ),
      ),
      Expanded(
        child: Slider(
          key: ValueKey('rgb_$name'),
          value: value.toDouble(),
          max: 255,
          activeColor: tint,
          inactiveColor: tint.withValues(alpha: 0.2),
          onChanged: (next) => onChanged(next.round()),
        ),
      ),
      SizedBox(
        width: 34,
        child: Text(
          '$value',
          textAlign: TextAlign.end,
          style: TextStyle(color: AppColors.textPrimary, fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const ValueKey('rgb_dialog'),
    backgroundColor: AppColors.dialogBackground,
    title: Text(
      tx(en: 'Pick a color', pt: 'Escolha uma cor', es: 'Elige un color'),
      style: TextStyle(color: AppColors.textPrimary),
    ),
    content: SizedBox(
      width: 340,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: _color,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: _color.withValues(alpha: 0.5), blurRadius: 14)],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextField(
                  key: const ValueKey('rgb_hex'),
                  controller: _hex,
                  onChanged: _typed,
                  maxLength: 7,
                  style: TextStyle(color: AppColors.textPrimary, letterSpacing: 1.5),
                  decoration: InputDecoration(
                    prefixText: '# ',
                    counterText: '',
                    labelText: 'HEX',
                    labelStyle: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _channel('r', 'R', _red, const Color(0xFFFF5252), (value) => _set(red: value)),
          _channel('g', 'G', _green, const Color(0xFF00E676), (value) => _set(green: value)),
          _channel('b', 'B', _blue, const Color(0xFF3D8BFF), (value) => _set(blue: value)),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
      ),
      FilledButton(
        key: const ValueKey('rgb_apply'),
        onPressed: () => Navigator.pop(context, _color),
        child: Text(tx(en: 'Use this color', pt: 'Usar esta cor', es: 'Usar este color')),
      ),
    ],
  );
}

class ThemesTab extends ConsumerWidget {
  const ThemesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    final notifier = ref.read(appearanceProvider.notifier);
    final contacts = ref.watch(contactsProvider);
    final styled = [
      for (final contact in contacts)
        if (look.friends.containsKey(contact.id)) contact,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Header(tx(en: 'THEME', pt: 'TEMA', es: 'TEMA')),
        _Panel(
          child: Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final palette in AppPalette.all)
                _Selectable(
                  key: ValueKey('theme_palette_${palette.id}'),
                  selected: look.palette.id == palette.id,
                  label: palette.label,
                  onTap: () => notifier.setPalette(palette),
                  child: _PaletteCard(palette: palette, accent: look.accent),
                ),
            ],
          ),
        ),
        _Header(tx(en: 'ACCENT COLOR', pt: 'COR DE DESTAQUE', es: 'COLOR DE DESTACADO')),
        _Panel(
          child: ColorDots(
            selected: look.accent,
            onSelected: (color) {
              if (color != null) notifier.setCustomAccent(color);
            },
          ),
        ),
        _Header(tx(en: 'FONT', pt: 'FONTE', es: 'FUENTE')),
        _Panel(
          child: FontPicker(selected: look.font, onSelected: (font) => notifier.setFont(font ?? AppFont.system)),
        ),
        _Header(tx(en: 'CHAT BACKGROUND', pt: 'FUNDO DAS CONVERSAS', es: 'FONDO DE LOS CHATS')),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BackdropPicker(selected: look.chatBackground, onSelected: (id) => notifier.setChatBackground(id ?? 'none')),
              const SizedBox(height: 12),
              Text(
                tx(
                  en: 'Dim the background so messages stay readable',
                  pt: 'Escurecer o fundo para as mensagens ficarem legíveis',
                  es: 'Oscurecer el fondo para que los mensajes se lean bien',
                ),
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              Slider(
                key: const ValueKey('theme_background_dim'),
                value: look.backgroundDim,
                max: 0.85,
                divisions: 17,
                label: '${(look.backgroundDim * 100).round()}%',
                onChanged: notifier.setBackgroundDim,
              ),
            ],
          ),
        ),
        _Header(tx(en: 'VIDEO PLAYER', pt: 'PLAYER DE VÍDEO', es: 'REPRODUCTOR DE VÍDEO')),
        _Panel(
          child: Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final skin in PlayerSkin.values)
                _Selectable(
                  key: ValueKey('theme_player_${skin.name}'),
                  selected: look.player == skin,
                  label: skin.label,
                  onTap: () => notifier.setPlayer(skin),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PlayerSkinPreview(skin: skin),
                      const SizedBox(height: 6),
                      Text(
                        skin.label,
                        style: TextStyle(color: AppColors.textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _Header(tx(en: 'VOICE MESSAGES', pt: 'MENSAGENS DE ÁUDIO', es: 'MENSAJES DE VOZ')),
        _Panel(
          child: Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final skin in AudioSkin.values)
                _Selectable(
                  key: ValueKey('theme_audio_${skin.name}'),
                  selected: look.audio == skin,
                  label: skin.label,
                  onTap: () => notifier.setAudio(skin),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AudioSkinPreview(skin: skin),
                      const SizedBox(height: 6),
                      Text(
                        skin.label,
                        style: TextStyle(color: AppColors.textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _Header(tx(en: 'PHOTOS', pt: 'FOTOS', es: 'FOTOS')),
        _Panel(
          child: Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final skin in ImageSkin.values)
                _Selectable(
                  key: ValueKey('theme_image_${skin.name}'),
                  selected: look.image == skin,
                  label: skin.label,
                  onTap: () => notifier.setImage(skin),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ImageSkinPreview(skin: skin),
                      const SizedBox(height: 6),
                      Text(
                        skin.label,
                        style: TextStyle(color: AppColors.textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _Header(tx(en: 'PHOTO AND VIDEO SIZE', pt: 'TAMANHO DE FOTOS E VÍDEOS', es: 'TAMAÑO DE FOTOS Y VÍDEOS')),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tx(
                  en: 'How big photos and videos show up in conversations',
                  pt: 'O tamanho em que fotos e vídeos aparecem nas conversas',
                  es: 'El tamaño con que se ven las fotos y los vídeos en los chats',
                ),
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  for (final size in MediaSize.values)
                    _Selectable(
                      key: ValueKey('theme_media_${size.name}'),
                      selected: look.mediaSize == size,
                      label: size.label,
                      onTap: () => notifier.setMediaSize(size),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 76,
                            height: 64,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: 32 * size.scale,
                                height: 24 * size.scale,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                  gradient: LinearGradient(colors: [AppColors.accent.withValues(alpha: 0.8), AppColors.accent.withValues(alpha: 0.35)]),
                                ),
                                child: Icon(Icons.image_rounded, size: 11 * size.scale, color: Colors.white),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            size.label,
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        _Header(tx(en: 'PER FRIEND', pt: 'POR AMIGO', es: 'POR AMIGO')),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tx(
                  en: 'Give each conversation its own background, font and bubble color. Only you see it.',
                  pt: 'Dê a cada conversa seu próprio fundo, fonte e cor de balão. Só você vê.',
                  es: 'Dale a cada chat su propio fondo, fuente y color de burbuja. Solo tú lo ves.',
                ),
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 8),
              for (final contact in styled)
                ListTile(
                  key: ValueKey('theme_friend_${contact.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: AppAvatar(photo: contact.photo, name: contact.name),
                  title: Text(contact.name, style: TextStyle(color: AppColors.textPrimary)),
                  subtitle: Text(_summary(look.friend(contact.id)), style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                  trailing: IconButton(
                    tooltip: tx(en: 'Remove customization', pt: 'Remover personalização', es: 'Quitar personalización'),
                    icon: Icon(Icons.close_rounded, color: AppColors.textMuted),
                    onPressed: () => notifier.setFriend(contact.id, const FriendStyle()),
                  ),
                  onTap: () => showFriendStyleDialog(context, contact.id, contact.name),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('theme_friend_add'),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: Text(tx(en: 'Customize a friend', pt: 'Personalizar um amigo', es: 'Personalizar un amigo')),
                  onPressed: contacts.isEmpty ? null : () => _pickFriend(context, contacts),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const ValueKey('theme_reset'),
            icon: const Icon(Icons.restart_alt_rounded),
            label: Text(tx(en: 'Restore the default theme', pt: 'Restaurar o tema padrão', es: 'Restaurar el tema predeterminado')),
            onPressed: notifier.reset,
          ),
        ),
      ],
    );
  }

  String _summary(FriendStyle style) => [
    if (style.background != null) ChatBackdrops.label(style.background!),
    if (style.font != null) style.font!.label,
    if (style.bubble != null) tx(en: 'bubble color', pt: 'cor do balão', es: 'color de burbuja'),
  ].join(' · ');

  Future<void> _pickFriend(BuildContext context, List<Contact> contacts) async {
    final contact = await showDialog<Contact>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(tx(en: 'Choose a friend', pt: 'Escolha um amigo', es: 'Elige un amigo')),
        children: [
          SizedBox(
            width: 360,
            height: 420,
            child: ListView(
              children: [
                for (final contact in contacts)
                  ListTile(
                    key: ValueKey('theme_pick_${contact.id}'),
                    leading: AppAvatar(photo: contact.photo, name: contact.name),
                    title: Text(contact.name),
                    onTap: () => Navigator.pop(context, contact),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (contact != null && context.mounted) await showFriendStyleDialog(context, contact.id, contact.name);
  }
}

Future<void> showFriendStyleDialog(BuildContext context, String peerId, String name) => showDialog<void>(
  context: context,
  builder: (context) => _FriendStyleDialog(peerId: peerId, name: name),
);

class _FriendStyleDialog extends ConsumerWidget {
  const _FriendStyleDialog({required this.peerId, required this.name});

  final String peerId;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    final style = look.friend(peerId);
    final notifier = ref.read(appearanceProvider.notifier);
    void save(FriendStyle next) => notifier.setFriend(peerId, next);
    return AlertDialog(
      key: const ValueKey('friend_style_dialog'),
      title: Text(tx(en: 'Customize chat with $name', pt: 'Personalizar conversa com $name', es: 'Personalizar chat con $name')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 120,
                  child: StyledConversation(peerId: peerId, child: const _BubblePreview()),
                ),
              ),
              _Header(tx(en: 'BACKGROUND', pt: 'FUNDO', es: 'FONDO')),
              BackdropPicker(
                allowInherit: true,
                selected: style.background,
                onSelected: (id) => save(style.copyWith(background: () => id)),
              ),
              _Header(tx(en: 'FONT', pt: 'FONTE', es: 'FUENTE')),
              FontPicker(
                allowInherit: true,
                selected: style.font,
                onSelected: (font) => save(style.copyWith(font: () => font)),
              ),
              _Header(tx(en: 'MY BUBBLE COLOR', pt: 'COR DOS MEUS BALÕES', es: 'COLOR DE MIS BURBUJAS')),
              ColorDots(
                prefix: 'friend_bubble',
                allowInherit: true,
                selected: style.bubble,
                onSelected: (color) => save(style.copyWith(bubble: () => color)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => save(const FriendStyle()),
          child: Text(tx(en: 'Reset', pt: 'Restaurar', es: 'Restablecer')),
        ),
        FilledButton(
          key: const ValueKey('friend_style_done'),
          onPressed: () => Navigator.pop(context),
          child: Text(tx(en: 'Done', pt: 'Pronto', es: 'Listo')),
        ),
      ],
    );
  }
}

class _BubblePreview extends StatelessWidget {
  const _BubblePreview();

  @override
  Widget build(BuildContext context) {
    final style = ConversationStyle.maybeOf(context);
    final tint = style?.bubble ?? AppColors.neonCyan;
    final solid = style?.bubble != null;
    final text = TextStyle(color: AppColors.textPrimary, fontSize: 14 * (style?.font.scale ?? 1), fontFamily: style?.font.family);
    Widget bubble(String value, bool mine) => Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: mine ? tint.withValues(alpha: solid ? 0.28 : 0.1) : AppColors.bubbleFriend,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: mine ? tint.withValues(alpha: solid ? 0.6 : 0.3) : AppColors.border),
        ),
        child: Text(value, style: text),
      ),
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        bubble(tx(en: 'Hey! How are you?', pt: 'Oi! Tudo bem?', es: '¡Hola! ¿Qué tal?'), false),
        bubble(tx(en: 'All good, and you? 👻', pt: 'Tudo ótimo, e você? 👻', es: 'Todo bien, ¿y tú? 👻'), true),
      ],
    );
  }
}
