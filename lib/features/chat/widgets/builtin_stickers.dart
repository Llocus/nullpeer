import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';

enum StickerStyle { ghost, badge }

class BuiltinSticker {
  const BuiltinSticker({required this.id, required this.emoji, required this.text, required this.color, required this.style, required this.name});

  final String id;
  final String emoji;
  final String text;
  final Color color;
  final StickerStyle style;
  final String name;
}

class BuiltinPack {
  const BuiltinPack({required this.id, required this.icon, required this.name, required this.stickers});

  final String id;
  final String icon;
  final String name;
  final List<BuiltinSticker> stickers;
}

List<BuiltinPack> get builtinPacks => [
  BuiltinPack(
    id: 'nullpeer',
    icon: '👻',
    name: 'NullPeer Neon',
    stickers: [
      BuiltinSticker(
        id: 'ghost_wave',
        emoji: '👋',
        text: '(* ^ ω ^)',
        color: AppColors.neonCyan,
        style: StickerStyle.ghost,
        name: tx(en: 'Waving ghost', pt: 'Fantasma acenando', es: 'Fantasma saludando'),
      ),
      BuiltinSticker(
        id: 'ghost_love',
        emoji: '💖',
        text: '(♥ ω ♥)',
        color: const Color(0xFFFF2A6D),
        style: StickerStyle.ghost,
        name: tx(en: 'Ghost in love', pt: 'Fantasma apaixonado', es: 'Fantasma enamorado'),
      ),
      BuiltinSticker(
        id: 'ghost_laugh',
        emoji: '🤣',
        text: '(≧ ▽ ≦)',
        color: const Color(0xFF05FFA1),
        style: StickerStyle.ghost,
        name: tx(en: 'Laughing ghost', pt: 'Fantasma rindo', es: 'Fantasma riendo'),
      ),
      BuiltinSticker(
        id: 'ghost_cool',
        emoji: '🕶️',
        text: '( •_•)>⌐■-■',
        color: const Color(0xFFBD00FF),
        style: StickerStyle.ghost,
        name: tx(en: 'Cool ghost', pt: 'Fantasma estiloso', es: 'Fantasma con estilo'),
      ),
      BuiltinSticker(
        id: 'ghost_hacker',
        emoji: '⚡',
        text: '[ 010101 ]',
        color: const Color(0xFF00FF66),
        style: StickerStyle.ghost,
        name: tx(en: 'Hacker ghost', pt: 'Fantasma hacker', es: 'Fantasma hacker'),
      ),
      BuiltinSticker(
        id: 'ghost_shocked',
        emoji: '❗',
        text: '(° ロ ° )',
        color: const Color(0xFFFFE600),
        style: StickerStyle.ghost,
        name: tx(en: 'Shocked ghost', pt: 'Fantasma chocado', es: 'Fantasma sorprendido'),
      ),
      BuiltinSticker(
        id: 'ghost_cry',
        emoji: '💧',
        text: '(╥ ﹏ ╥)',
        color: const Color(0xFF0091FF),
        style: StickerStyle.ghost,
        name: tx(en: 'Sad ghost', pt: 'Fantasma triste', es: 'Fantasma triste'),
      ),
      BuiltinSticker(
        id: 'ghost_fire',
        emoji: '🔥',
        text: '(ง •̀_•́)ง',
        color: const Color(0xFFFF5500),
        style: StickerStyle.ghost,
        name: tx(en: 'Ghost on fire', pt: 'Fantasma no fogo', es: 'Fantasma en llamas'),
      ),
      BuiltinSticker(
        id: 'ghost_party',
        emoji: '🎉',
        text: '＼(＾▽＾)／',
        color: const Color(0xFFFF00D4),
        style: StickerStyle.ghost,
        name: tx(en: 'Party ghost', pt: 'Fantasma festeiro', es: 'Fantasma fiestero'),
      ),
      BuiltinSticker(
        id: 'ghost_sleep',
        emoji: '🌙',
        text: '(￣o￣) zzZ',
        color: const Color(0xFF7000FF),
        style: StickerStyle.ghost,
        name: tx(en: 'Sleeping ghost', pt: 'Fantasma dormindo', es: 'Fantasma durmiendo'),
      ),
      BuiltinSticker(
        id: 'ghost_ninja',
        emoji: '🗡️',
        text: '┬┴┬┴┤( ͡° ͜ʖ├┬┴┬┴',
        color: const Color(0xFF00F5FF),
        style: StickerStyle.ghost,
        name: tx(en: 'Ninja ghost', pt: 'Fantasma ninja', es: 'Fantasma ninja'),
      ),
      BuiltinSticker(
        id: 'ghost_100',
        emoji: '💯',
        text: '(b ᵔ▽ᵔ)b',
        color: const Color(0xFF00FFC2),
        style: StickerStyle.ghost,
        name: tx(en: 'Perfect score ghost', pt: 'Fantasma nota 100', es: 'Fantasma nota 100'),
      ),
    ],
  ),
  BuiltinPack(
    id: 'memes',
    icon: '🐸',
    name: tx(en: 'Memes & Reactions', pt: 'Memes & Reações', es: 'Memes y reacciones'),
    stickers: [
      BuiltinSticker(id: 'meme_stonks', emoji: '📈', text: 'STONKS', color: const Color(0xFF00E676), style: StickerStyle.badge, name: 'Stonks'),
      BuiltinSticker(id: 'meme_not_stonks', emoji: '📉', text: 'NOT STONKS', color: const Color(0xFFFF1744), style: StickerStyle.badge, name: 'Not Stonks'),
      BuiltinSticker(id: 'meme_brain', emoji: '🧠', text: 'BIG BRAIN', color: const Color(0xFFE040FB), style: StickerStyle.badge, name: 'Galaxy Brain'),
      BuiltinSticker(id: 'meme_sus', emoji: '🧐', text: 'SUS', color: const Color(0xFFFF9100), style: StickerStyle.badge, name: 'Sus'),
      BuiltinSticker(id: 'meme_gg', emoji: '🏆', text: 'GG WP', color: const Color(0xFFFFD700), style: StickerStyle.badge, name: 'Good Game'),
      BuiltinSticker(id: 'meme_f', emoji: '🕯️', text: 'PRESS F', color: const Color(0xFF90A4AE), style: StickerStyle.badge, name: 'Press F'),
    ],
  ),
  BuiltinPack(
    id: 'animals',
    icon: '🐱',
    name: tx(en: 'Cute Critters', pt: 'Bichinhos Fofos', es: 'Animalitos tiernos'),
    stickers: [
      BuiltinSticker(
        id: 'animal_cat_love',
        emoji: '😻',
        text: tx(en: 'MEOW!', pt: 'MIAU!', es: '¡MIAU!'),
        color: const Color(0xFFFF4081),
        style: StickerStyle.badge,
        name: tx(en: 'Loving kitten', pt: 'Gatinho amor', es: 'Gatito amoroso'),
      ),
      BuiltinSticker(
        id: 'animal_dog_happy',
        emoji: '🐶',
        text: tx(en: 'WOOF!', pt: 'AU AU!', es: '¡GUAU!'),
        color: const Color(0xFFFFB300),
        style: StickerStyle.badge,
        name: tx(en: 'Happy puppy', pt: 'Cachorrinho feliz', es: 'Perrito feliz'),
      ),
      BuiltinSticker(
        id: 'animal_fox_smart',
        emoji: '🦊',
        text: tx(en: 'GENIUS!', pt: 'GENIAL!', es: '¡GENIAL!'),
        color: const Color(0xFFFF6D00),
        style: StickerStyle.badge,
        name: tx(en: 'Clever fox', pt: 'Raposa esperta', es: 'Zorro listo'),
      ),
      BuiltinSticker(
        id: 'animal_frog_chill',
        emoji: '🐸',
        text: 'RELAX',
        color: const Color(0xFF00E676),
        style: StickerStyle.badge,
        name: tx(en: 'Chill frog', pt: 'Sapinho tranquilo', es: 'Ranita tranquila'),
      ),
    ],
  ),
];

BuiltinSticker? builtinSticker(String id) {
  for (final pack in builtinPacks) {
    for (final sticker in pack.stickers) {
      if (sticker.id == id) return sticker;
    }
  }
  return null;
}

class BuiltinStickerArt extends StatelessWidget {
  const BuiltinStickerArt({super.key, required this.sticker, this.size = 120});

  final BuiltinSticker sticker;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: sticker.name,
    image: true,
    child: ExcludeSemantics(
      child: SizedBox.square(dimension: size, child: sticker.style == StickerStyle.ghost ? _ghost() : _badge()),
    ),
  );

  Widget _ghost() {
    final glow = sticker.color;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size * 0.82,
          height: size * 0.85,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [glow.withValues(alpha: 0.25), const Color(0xFF141923).withValues(alpha: 0.95)],
            ),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(size * 0.45),
              topRight: Radius.circular(size * 0.45),
              bottomLeft: Radius.circular(size * 0.25),
              bottomRight: Radius.circular(size * 0.1),
            ),
            border: Border.all(color: glow, width: 2.2),
            boxShadow: [BoxShadow(color: glow.withValues(alpha: 0.45), blurRadius: 16, spreadRadius: 1)],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(height: size * 0.04),
              Text(
                '👻',
                style: TextStyle(
                  fontSize: size * 0.28,
                  shadows: [Shadow(color: glow, blurRadius: 12)],
                ),
              ),
              SizedBox(height: size * 0.03),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    sticker.text,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: size * 0.12,
                      letterSpacing: 0.5,
                      shadows: [Shadow(color: glow, blurRadius: 8)],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            padding: EdgeInsets.all(size * 0.03),
            decoration: BoxDecoration(
              color: AppColors.background,
              shape: BoxShape.circle,
              border: Border.all(color: glow, width: 1.5),
              boxShadow: [BoxShadow(color: glow.withValues(alpha: 0.5), blurRadius: 8)],
            ),
            child: Text(sticker.emoji, style: TextStyle(fontSize: size * 0.22)),
          ),
        ),
      ],
    );
  }

  Widget _badge() {
    final accent = sticker.color;
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(size * 0.2),
        border: Border.all(color: accent.withValues(alpha: 0.8), width: 2),
        boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.35), blurRadius: 12, spreadRadius: 1)],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(sticker.emoji, style: TextStyle(fontSize: size * 0.42)),
          SizedBox(height: size * 0.03),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: accent.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8)),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                sticker.text,
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: size * 0.12, letterSpacing: 1.2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
