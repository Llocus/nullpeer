import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import 'emoji_mix.dart';
import 'live_stickers.dart';

enum StickerStyle { ghost, badge, live }

class BuiltinSticker {
  const BuiltinSticker({
    required this.id,
    required this.emoji,
    required this.text,
    required this.color,
    required this.style,
    required this.name,
    this.look,
    this.picture,
  });

  final String id;
  final String emoji;
  final String text;
  final Color color;
  final StickerStyle style;
  final String name;
  final LiveLook? look;
  final String? picture;

  String? get asset => picture ?? (illustratedStickers.contains(id) ? 'assets/stickers/$id.webp' : null);
}

const illustratedStickers = {
  'ghost_100',
  'ghost_angel',
  'ghost_angry',
  'ghost_bday',
  'ghost_beer',
  'ghost_cool',
  'ghost_cry',
  'ghost_dj',
  'ghost_fire',
  'ghost_gamer',
  'ghost_hacker',
  'ghost_hug',
  'ghost_king',
  'ghost_laugh',
  'ghost_love',
  'ghost_morning',
  'ghost_music',
  'ghost_ninja',
  'ghost_party',
  'ghost_popcorn',
  'ghost_shocked',
  'ghost_sleep',
  'ghost_sorry',
  'ghost_wave',
  'meme_brain',
  'meme_coffee',
  'meme_confused',
  'meme_dead',
  'meme_f',
  'meme_friday',
  'meme_gg',
  'meme_gym',
  'meme_help',
  'meme_launch',
  'meme_not_stonks',
  'meme_ok',
  'meme_rich',
  'meme_stonks',
  'meme_sus',
  'meme_whatever',
};

class BuiltinPack {
  const BuiltinPack({required this.id, required this.icon, required this.name, required this.stickers});

  final String id;
  final String icon;
  final String name;
  final List<BuiltinSticker> stickers;
}

BuiltinSticker _live(String id, String name, String caption, LiveLook look) => BuiltinSticker(
  id: id,
  emoji: look.character ?? '👻',
  text: caption,
  color: look.body ?? AppColors.neonCyan,
  style: StickerStyle.live,
  name: name,
  look: look,
);

const _cyan = Color(0xFF7FE7FF);
const _pink = Color(0xFFFF8FB8);
const _mint = Color(0xFF7DFFC4);
const _lilac = Color(0xFFC7A6FF);
const _lemon = Color(0xFFFFF07A);
const _peach = Color(0xFFFFB38A);
const _sky = Color(0xFF8AB8FF);
const _snow = Color(0xFFF2F6FF);

List<BuiltinPack> get builtinPacks => [
  BuiltinPack(
    id: 'nullpeer',
    icon: '👻',
    name: tx(en: 'Null the Ghost', pt: 'Null, o Fantasminha', es: 'Null, el Fantasmita'),
    stickers: [
      _live(
        'ghost_wave',
        tx(en: 'Waving ghost', pt: 'Fantasma acenando', es: 'Fantasma saludando'),
        tx(en: 'HI!', pt: 'OI!', es: '¡HOLA!'),
        const LiveLook(body: _cyan, mouth: LiveMouth.grin, motion: LiveMotion.sway, effect: LiveEffect.sparkles),
      ),
      _live(
        'ghost_love',
        tx(en: 'Ghost in love', pt: 'Fantasma apaixonado', es: 'Fantasma enamorado'),
        'NULLLOVE',
        const LiveLook(body: _pink, eyes: LiveEyes.hearts, mouth: LiveMouth.smile, motion: LiveMotion.pulse, effect: LiveEffect.hearts),
      ),
      _live(
        'ghost_laugh',
        tx(en: 'Laughing ghost', pt: 'Fantasma rindo', es: 'Fantasma riendo'),
        tx(en: 'LMAOOO', pt: 'KKKKKKK', es: 'JAJAJAJA'),
        const LiveLook(body: _mint, eyes: LiveEyes.happy, mouth: LiveMouth.laugh, motion: LiveMotion.shake, effect: LiveEffect.joyTears),
      ),
      _live(
        'ghost_cool',
        tx(en: 'Cool ghost', pt: 'Fantasma estiloso', es: 'Fantasma con estilo'),
        tx(en: 'TOO COOL', pt: 'NEM LIGO', es: 'ME DA IGUAL'),
        const LiveLook(hat: LiveHat.headphones, body: _lilac, eyes: LiveEyes.shades, mouth: LiveMouth.smirk, motion: LiveMotion.sway, blush: false),
      ),
      _live(
        'ghost_hacker',
        tx(en: 'Hacker ghost', pt: 'Fantasma hacker', es: 'Fantasma hacker'),
        tx(en: "I'M IN", pt: 'TÔ DENTRO', es: 'ESTOY DENTRO'),
        const LiveLook(
          hat: LiveHat.beanie,
          body: Color(0xFF6BFF9E),
          eyes: LiveEyes.shades,
          mouth: LiveMouth.smirk,
          motion: LiveMotion.bob,
          effect: LiveEffect.sparkles,
          blush: false,
        ),
      ),
      _live(
        'ghost_shocked',
        tx(en: 'Shocked ghost', pt: 'Fantasma chocado', es: 'Fantasma sorprendido'),
        tx(en: 'WHAT?!', pt: 'OI?!', es: '¡¿QUÉ?!'),
        const LiveLook(body: _lemon, eyes: LiveEyes.wide, mouth: LiveMouth.open, motion: LiveMotion.shake, effect: LiveEffect.alarm, blush: false),
      ),
      _live(
        'ghost_cry',
        tx(en: 'Sad ghost', pt: 'Fantasma triste', es: 'Fantasma triste'),
        tx(en: 'CRYING', pt: 'CHORANDO', es: 'LLORANDO'),
        const LiveLook(body: _sky, eyes: LiveEyes.happy, mouth: LiveMouth.wobbly, motion: LiveMotion.bob, effect: LiveEffect.tears),
      ),
      _live(
        'ghost_fire',
        tx(en: 'Ghost on fire', pt: 'Fantasma no fogo', es: 'Fantasma en llamas'),
        tx(en: "IT'S LIT", pt: 'TÁ PEGANDO FOGO', es: 'ESTÁ QUE ARDE'),
        const LiveLook(
          hat: LiveHat.bandana,
          body: _peach,
          eyes: LiveEyes.angry,
          mouth: LiveMouth.grin,
          motion: LiveMotion.jump,
          effect: LiveEffect.flames,
          blush: false,
        ),
      ),
      _live(
        'ghost_party',
        tx(en: 'Party ghost', pt: 'Fantasma festeiro', es: 'Fantasma fiestero'),
        tx(en: "LET'S GO!", pt: 'BORA!', es: '¡VAMOS!'),
        const LiveLook(
          hat: LiveHat.party,
          body: Color(0xFFFF9BF0),
          eyes: LiveEyes.happy,
          mouth: LiveMouth.laugh,
          motion: LiveMotion.jump,
          effect: LiveEffect.confetti,
        ),
      ),
      _live(
        'ghost_sleep',
        tx(en: 'Sleeping ghost', pt: 'Fantasma dormindo', es: 'Fantasma durmiendo'),
        tx(en: 'NIGHTY NIGHT', pt: 'BOA NOITE', es: 'BUENAS NOCHES'),
        const LiveLook(body: _lilac, eyes: LiveEyes.sleepy, mouth: LiveMouth.flat, motion: LiveMotion.float, effect: LiveEffect.snooze),
      ),
      _live(
        'ghost_ninja',
        tx(en: 'Sneaky ghost', pt: 'Fantasma espiando', es: 'Fantasma espiando'),
        tx(en: 'WATCHING', pt: 'DE OLHO', es: 'TE VIGILO'),
        const LiveLook(body: _snow, eyes: LiveEyes.side, mouth: LiveMouth.flat, motion: LiveMotion.sway, blush: false),
      ),
      _live(
        'ghost_100',
        tx(en: 'Perfect score ghost', pt: 'Fantasma nota 100', es: 'Fantasma nota 100'),
        tx(en: 'TOP!', pt: 'TOP!', es: '¡TOP!'),
        const LiveLook(hat: LiveHat.crown, body: _mint, eyes: LiveEyes.sparkle, mouth: LiveMouth.grin, motion: LiveMotion.jump, effect: LiveEffect.thumbs),
      ),
      _live(
        'ghost_hug',
        tx(en: 'Hugging ghost', pt: 'Fantasma abraçando', es: 'Fantasma abrazando'),
        tx(en: 'HUGS', pt: 'ABRAÇO', es: 'ABRAZO'),
        const LiveLook(body: _pink, eyes: LiveEyes.happy, mouth: LiveMouth.smile, motion: LiveMotion.pulse, effect: LiveEffect.hug),
      ),
      _live(
        'ghost_morning',
        tx(en: 'Good morning ghost', pt: 'Fantasma bom dia', es: 'Fantasma buenos días'),
        tx(en: 'GOOD MORNING', pt: 'BOM DIA', es: 'BUENOS DÍAS'),
        const LiveLook(prop: '☕', body: _lemon, eyes: LiveEyes.sleepy, mouth: LiveMouth.smile, motion: LiveMotion.bob),
      ),
      _live(
        'ghost_angel',
        tx(en: 'Angel ghost', pt: 'Fantasma anjinho', es: 'Fantasma angelito'),
        tx(en: 'INNOCENT', pt: 'INOCENTE', es: 'INOCENTE'),
        const LiveLook(body: _snow, eyes: LiveEyes.happy, mouth: LiveMouth.smile, motion: LiveMotion.float, effect: LiveEffect.halo),
      ),
      _live(
        'ghost_angry',
        tx(en: 'Angry ghost', pt: 'Fantasma bravo', es: 'Fantasma enojado'),
        tx(en: 'UGH!', pt: 'AFF!', es: '¡UFF!'),
        const LiveLook(body: _peach, eyes: LiveEyes.angry, mouth: LiveMouth.frown, motion: LiveMotion.shake, effect: LiveEffect.steam, blush: false),
      ),
      _live(
        'ghost_music',
        tx(en: 'Guitar ghost', pt: 'Fantasma violeiro', es: 'Fantasma guitarrista'),
        tx(en: 'FOR OUR JOY!!!', pt: 'PARA NOSSA ALEGRIA!!!', es: '¡¡¡PARA NUESTRA ALEGRÍA!!!'),
        const LiveLook(hat: LiveHat.bandana, prop: '🎸', eyes: LiveEyes.sparkle, mouth: LiveMouth.laugh, motion: LiveMotion.sway, effect: LiveEffect.sparkles),
      ),
      _live(
        'ghost_beer',
        tx(en: 'Beer money ghost', pt: 'Fantasma da cervejinha', es: 'Fantasma de la cervecita'),
        tx(en: 'IT\'S FOR A BEER!', pt: 'É PRA CERVEJINHA!', es: '¡ES PARA UNA CERVECITA!'),
        const LiveLook(hat: LiveHat.beanie, prop: '🍺', eyes: LiveEyes.side, mouth: LiveMouth.grin, motion: LiveMotion.bob, blush: false),
      ),
      _live(
        'ghost_dj',
        tx(en: 'DJ ghost', pt: 'Fantasma DJ', es: 'Fantasma DJ'),
        tx(en: 'TURN IT UP', pt: 'SOLTA O SOM', es: 'SUBE EL VOLUMEN'),
        const LiveLook(hat: LiveHat.headphones, prop: '🎤', eyes: LiveEyes.happy, mouth: LiveMouth.laugh, motion: LiveMotion.jump, effect: LiveEffect.confetti),
      ),
      _live(
        'ghost_popcorn',
        tx(en: 'Popcorn ghost', pt: 'Fantasma da pipoca', es: 'Fantasma de las palomitas'),
        tx(en: 'POPCORN!', pt: 'PIPOCA!', es: '¡PALOMITAS!'),
        const LiveLook(prop: '🍿', eyes: LiveEyes.side, mouth: LiveMouth.smirk, motion: LiveMotion.bob, blush: false),
      ),
      _live(
        'ghost_king',
        tx(en: 'King ghost', pt: 'Fantasma brabo', es: 'Fantasma rey'),
        tx(en: 'THE GOAT', pt: 'O BRABO', es: 'EL MEJOR'),
        const LiveLook(hat: LiveHat.crown, eyes: LiveEyes.shades, mouth: LiveMouth.smirk, motion: LiveMotion.sway, effect: LiveEffect.sparkles, blush: false),
      ),
      _live(
        'ghost_bday',
        tx(en: 'Birthday ghost', pt: 'Fantasma aniversário', es: 'Fantasma cumpleañero'),
        tx(en: 'HAPPY BIRTHDAY', pt: 'PARABÉNS!', es: '¡FELICIDADES!'),
        const LiveLook(hat: LiveHat.party, prop: '🎂', eyes: LiveEyes.happy, mouth: LiveMouth.laugh, motion: LiveMotion.jump, effect: LiveEffect.confetti),
      ),
      _live(
        'ghost_gamer',
        tx(en: 'Gamer ghost', pt: 'Fantasma gamer', es: 'Fantasma gamer'),
        tx(en: "LET'S PLAY", pt: 'BORA JOGAR', es: 'A JUGAR'),
        const LiveLook(hat: LiveHat.headphones, prop: '🎮', eyes: LiveEyes.angry, mouth: LiveMouth.grin, motion: LiveMotion.shake, blush: false),
      ),
      _live(
        'ghost_sorry',
        tx(en: 'Sorry ghost', pt: 'Fantasma arrependido', es: 'Fantasma arrepentido'),
        tx(en: 'MY BAD', pt: 'FOI MAL', es: 'PERDÓN'),
        const LiveLook(prop: '🌹', eyes: LiveEyes.sleepy, mouth: LiveMouth.wobbly, motion: LiveMotion.sway, effect: LiveEffect.hearts),
      ),
    ],
  ),
  BuiltinPack(
    id: 'memes',
    icon: '😂',
    name: tx(en: 'Memes & Reactions', pt: 'Memes & Reações', es: 'Memes y reacciones'),
    stickers: [
      _live(
        'meme_stonks',
        'Stonks',
        'STONKS',
        const LiveLook(
          body: _mint,
          eyes: LiveEyes.money,
          mouth: LiveMouth.grin,
          motion: LiveMotion.jump,
          effect: LiveEffect.coins,
          blush: false,
          captionColor: Color(0xFF00E676),
        ),
      ),
      _live(
        'meme_not_stonks',
        'Not Stonks',
        'NOT STONKS',
        const LiveLook(
          body: _sky,
          eyes: LiveEyes.cross,
          mouth: LiveMouth.wobbly,
          motion: LiveMotion.bob,
          effect: LiveEffect.tears,
          blush: false,
          captionColor: Color(0xFFFF4D6D),
        ),
      ),
      _live(
        'meme_brain',
        tx(en: 'Big brain', pt: 'Cérebro gigante', es: 'Cerebro gigante'),
        'BIG BRAIN',
        const LiveLook(body: _lilac, eyes: LiveEyes.sparkle, mouth: LiveMouth.smirk, motion: LiveMotion.float, effect: LiveEffect.sparkles, blush: false),
      ),
      _live(
        'meme_sus',
        'Sus',
        tx(en: 'HUMM...', pt: 'HUMM...', es: 'HUMM...'),
        const LiveLook(body: _peach, eyes: LiveEyes.side, mouth: LiveMouth.flat, motion: LiveMotion.sway, blush: false),
      ),
      _live(
        'meme_gg',
        'Good Game',
        'GG WP',
        const LiveLook(hat: LiveHat.crown, body: _lemon, eyes: LiveEyes.happy, mouth: LiveMouth.grin, motion: LiveMotion.jump, effect: LiveEffect.confetti),
      ),
      _live(
        'meme_f',
        'Press F',
        'F',
        const LiveLook(
          body: Color(0xFFB8C4D6),
          eyes: LiveEyes.sleepy,
          mouth: LiveMouth.frown,
          motion: LiveMotion.float,
          effect: LiveEffect.tears,
          blush: false,
        ),
      ),
      _live(
        'meme_friday',
        tx(en: 'Friday!', pt: 'Sextou!', es: '¡Viernes!'),
        tx(en: 'IT\'S FRIDAY', pt: 'SEXTOU', es: 'YA ES VIERNES'),
        const LiveLook(hat: LiveHat.party, body: _pink, eyes: LiveEyes.shades, mouth: LiveMouth.tongue, motion: LiveMotion.jump, effect: LiveEffect.confetti),
      ),
      _live(
        'meme_help',
        tx(en: 'Help!', pt: 'Socorro!', es: '¡Socorro!'),
        tx(en: 'HELP', pt: 'SOCORRO', es: 'SOCORRO'),
        const LiveLook(body: _snow, eyes: LiveEyes.wide, mouth: LiveMouth.wobbly, motion: LiveMotion.shake, effect: LiveEffect.alarm, blush: false),
      ),
      _live(
        'meme_whatever',
        tx(en: "Don't care", pt: 'Tô nem aí', es: 'Me da igual'),
        tx(en: "DON'T CARE", pt: 'TÔ NEM AÍ', es: 'ME DA IGUAL'),
        const LiveLook(body: _cyan, eyes: LiveEyes.sleepy, mouth: LiveMouth.flat, motion: LiveMotion.sway, blush: false),
      ),
      _live(
        'meme_confused',
        tx(en: 'Confused', pt: 'Confuso', es: 'Confundido'),
        tx(en: 'HUH?', pt: 'HEIN?', es: '¿EH?'),
        const LiveLook(body: _lemon, eyes: LiveEyes.wide, mouth: LiveMouth.wobbly, motion: LiveMotion.sway, effect: LiveEffect.question, blush: false),
      ),
      _live(
        'meme_dead',
        tx(en: "I'm dead", pt: 'Morri', es: 'Me morí'),
        tx(en: "I'M DEAD", pt: 'MORRI KKKK', es: 'ME MORÍ'),
        const LiveLook(body: _snow, eyes: LiveEyes.cross, mouth: LiveMouth.tongue, motion: LiveMotion.float, effect: LiveEffect.halo, blush: false),
      ),
      _live(
        'meme_launch',
        tx(en: 'To the moon', pt: 'Rumo à lua', es: 'A la luna'),
        tx(en: 'TO THE MOON', pt: 'RUMO À LUA', es: 'A LA LUNA'),
        const LiveLook(body: _sky, eyes: LiveEyes.sparkle, mouth: LiveMouth.grin, motion: LiveMotion.float, effect: LiveEffect.rocket),
      ),
      _live(
        'meme_gym',
        tx(en: 'Gym mode', pt: 'Modo academia', es: 'Modo gimnasio'),
        tx(en: 'NO PAIN NO GAIN', pt: 'É O SHAPE', es: 'A ENTRENAR'),
        const LiveLook(
          hat: LiveHat.bandana,
          body: _peach,
          eyes: LiveEyes.angry,
          mouth: LiveMouth.grin,
          motion: LiveMotion.jump,
          effect: LiveEffect.muscles,
          blush: false,
        ),
      ),
      _live(
        'meme_coffee',
        tx(en: 'Need coffee', pt: 'Preciso de café', es: 'Necesito café'),
        tx(en: 'NEED COFFEE', pt: 'CAFÉ URGENTE', es: 'CAFÉ YA'),
        const LiveLook(body: _lilac, eyes: LiveEyes.cross, mouth: LiveMouth.flat, motion: LiveMotion.sway, effect: LiveEffect.coffee, blush: false),
      ),
      _live(
        'meme_ok',
        tx(en: 'Okay', pt: 'Beleza', es: 'Vale'),
        tx(en: 'OK BOOMER', pt: 'BELEZA', es: 'VALE'),
        const LiveLook(body: _mint, eyes: LiveEyes.wink, mouth: LiveMouth.smirk, motion: LiveMotion.bob, effect: LiveEffect.thumbs),
      ),
      _live(
        'meme_rich',
        tx(en: 'Payday', pt: 'Caiu o salário', es: 'Día de pago'),
        tx(en: 'PAYDAY', pt: 'CAIU O PIX', es: 'DÍA DE PAGO'),
        const LiveLook(
          hat: LiveHat.beanie,
          prop: '💰',
          body: _lemon,
          eyes: LiveEyes.money,
          mouth: LiveMouth.tongue,
          motion: LiveMotion.jump,
          effect: LiveEffect.coins,
          blush: false,
        ),
      ),
    ],
  ),
  BuiltinPack(
    id: 'animals',
    icon: '🐱',
    name: tx(en: 'Cute Critters', pt: 'Bichinhos Fofos', es: 'Animalitos tiernos'),
    stickers: [
      _live(
        'animal_cat_love',
        tx(en: 'Loving kitten', pt: 'Gatinho amor', es: 'Gatito amoroso'),
        tx(en: 'MEOW!', pt: 'MIAU!', es: '¡MIAU!'),
        const LiveLook(character: '😻', body: Color(0xFFFF4081), motion: LiveMotion.pulse, effect: LiveEffect.hearts),
      ),
      _live(
        'animal_dog_happy',
        tx(en: 'Happy puppy', pt: 'Cachorrinho feliz', es: 'Perrito feliz'),
        tx(en: 'WOOF!', pt: 'AU AU!', es: '¡GUAU!'),
        const LiveLook(character: '🐶', body: Color(0xFFFFB300), motion: LiveMotion.jump, effect: LiveEffect.sparkles),
      ),
      _live(
        'animal_fox_smart',
        tx(en: 'Clever fox', pt: 'Raposa esperta', es: 'Zorro listo'),
        tx(en: 'GENIUS!', pt: 'GENIAL!', es: '¡GENIAL!'),
        const LiveLook(character: '🦊', body: Color(0xFFFF6D00), motion: LiveMotion.sway, effect: LiveEffect.sparkles),
      ),
      _live(
        'animal_frog_chill',
        tx(en: 'Chill frog', pt: 'Sapinho tranquilo', es: 'Ranita tranquila'),
        'RELAX',
        const LiveLook(character: '🐸', body: Color(0xFF00E676), motion: LiveMotion.float, effect: LiveEffect.snooze),
      ),
      _live(
        'animal_capybara',
        tx(en: 'Capybara', pt: 'Capivara', es: 'Capibara'),
        tx(en: 'NO STRESS', pt: 'DE BOA', es: 'TRANQUI'),
        const LiveLook(character: '🦫', body: Color(0xFFC88A4A), motion: LiveMotion.float, effect: LiveEffect.sparkles),
      ),
      _live(
        'animal_panda_sleep',
        tx(en: 'Sleepy panda', pt: 'Panda com sono', es: 'Panda con sueño'),
        tx(en: 'SLEEPY', pt: 'SONINHO', es: 'SUEÑITO'),
        const LiveLook(character: '🐼', body: _snow, motion: LiveMotion.bob, effect: LiveEffect.snooze),
      ),
      _live(
        'animal_unicorn',
        tx(en: 'Unicorn', pt: 'Unicórnio', es: 'Unicornio'),
        tx(en: 'MAGIC', pt: 'MÁGICO', es: 'MÁGICO'),
        const LiveLook(character: '🦄', body: Color(0xFFE040FB), motion: LiveMotion.jump, effect: LiveEffect.confetti),
      ),
      _live(
        'animal_penguin',
        tx(en: 'Penguin hug', pt: 'Pinguim abraço', es: 'Pingüino abrazo'),
        tx(en: 'HUG ME', pt: 'ME ABRAÇA', es: 'ABRÁZAME'),
        const LiveLook(character: '🐧', body: _sky, motion: LiveMotion.sway, effect: LiveEffect.hearts),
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
  return EmojiMix.sticker(id);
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
      child: SizedBox.square(
        dimension: size,
        child: switch (sticker.look) {
          _ when sticker.asset != null => IllustratedSticker(asset: sticker.asset!, size: size),
          final look? => LiveStickerArt(look: look, caption: sticker.text, size: size),
          null => sticker.style == StickerStyle.ghost ? _ghost() : _badge(),
        },
      ),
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
