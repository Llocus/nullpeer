import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import 'builtin_stickers.dart';
import 'live_stickers.dart';

class _Trait {
  const _Trait(this.key, {this.color, this.eyes, this.mouth, this.effect, this.motion, this.ghost = false});

  final String key;
  final Color? color;
  final LiveEyes? eyes;
  final LiveMouth? mouth;
  final LiveEffect? effect;
  final LiveMotion? motion;
  final bool ghost;
}

const _yellow = Color(0xFFFFD84D);

const Map<String, _Trait> _traits = {
  '😀': _Trait('grin', eyes: LiveEyes.dot, mouth: LiveMouth.grin),
  '😁': _Trait('beam', eyes: LiveEyes.happy, mouth: LiveMouth.grin, motion: LiveMotion.jump),
  '😂': _Trait('joy', eyes: LiveEyes.happy, mouth: LiveMouth.laugh, effect: LiveEffect.joyTears, motion: LiveMotion.shake),
  '🤣': _Trait('rofl', eyes: LiveEyes.happy, mouth: LiveMouth.laugh, effect: LiveEffect.joyTears, motion: LiveMotion.sway),
  '😊': _Trait('blush', eyes: LiveEyes.happy, mouth: LiveMouth.smile),
  '😍': _Trait('heart_eyes', eyes: LiveEyes.hearts, mouth: LiveMouth.grin, motion: LiveMotion.pulse),
  '🥰': _Trait('adore', eyes: LiveEyes.happy, mouth: LiveMouth.smile, effect: LiveEffect.hearts, motion: LiveMotion.pulse),
  '😘': _Trait('kiss', eyes: LiveEyes.wink, mouth: LiveMouth.smirk, effect: LiveEffect.hearts),
  '😎': _Trait('cool', eyes: LiveEyes.shades, mouth: LiveMouth.smirk, motion: LiveMotion.sway),
  '🤩': _Trait('star_struck', eyes: LiveEyes.sparkle, mouth: LiveMouth.grin, effect: LiveEffect.sparkles),
  '😜': _Trait('wink_tongue', eyes: LiveEyes.wink, mouth: LiveMouth.tongue, motion: LiveMotion.jump),
  '😏': _Trait('smirk', eyes: LiveEyes.side, mouth: LiveMouth.smirk),
  '🙄': _Trait('eye_roll', eyes: LiveEyes.side, mouth: LiveMouth.flat),
  '😐': _Trait('neutral', eyes: LiveEyes.dot, mouth: LiveMouth.flat),
  '🤔': _Trait('thinking', eyes: LiveEyes.side, mouth: LiveMouth.wobbly, effect: LiveEffect.question),
  '😴': _Trait('sleeping', eyes: LiveEyes.sleepy, mouth: LiveMouth.flat, effect: LiveEffect.snooze, motion: LiveMotion.float),
  '😢': _Trait('sad', eyes: LiveEyes.happy, mouth: LiveMouth.frown, effect: LiveEffect.tears),
  '😭': _Trait('sob', eyes: LiveEyes.happy, mouth: LiveMouth.wobbly, effect: LiveEffect.tears, motion: LiveMotion.shake),
  '😡': _Trait('angry', color: Color(0xFFFF6B5A), eyes: LiveEyes.angry, mouth: LiveMouth.frown, effect: LiveEffect.steam, motion: LiveMotion.shake),
  '😱': _Trait('scream', eyes: LiveEyes.wide, mouth: LiveMouth.open, effect: LiveEffect.alarm, motion: LiveMotion.shake),
  '😮': _Trait('wow', eyes: LiveEyes.wide, mouth: LiveMouth.open),
  '🤑': _Trait('money_face', color: Color(0xFF7DFFA0), eyes: LiveEyes.money, mouth: LiveMouth.tongue, effect: LiveEffect.coins),
  '😇': _Trait('innocent', eyes: LiveEyes.happy, mouth: LiveMouth.smile, effect: LiveEffect.halo, motion: LiveMotion.float),
  '🥳': _Trait('partying', eyes: LiveEyes.happy, mouth: LiveMouth.laugh, effect: LiveEffect.confetti, motion: LiveMotion.jump),
  '🤗': _Trait('hug', eyes: LiveEyes.happy, mouth: LiveMouth.smile, effect: LiveEffect.hug),
  '🥶': _Trait('cold', color: Color(0xFF8AD4FF), eyes: LiveEyes.wide, mouth: LiveMouth.wobbly, motion: LiveMotion.shake),
  '🤢': _Trait('sick', color: Color(0xFF9BE36D), eyes: LiveEyes.cross, mouth: LiveMouth.wobbly),
  '🥵': _Trait('hot', color: Color(0xFFFF7A59), eyes: LiveEyes.sleepy, mouth: LiveMouth.tongue, effect: LiveEffect.flames),
  '💀': _Trait('skull', color: Color(0xFFF2F6FF), eyes: LiveEyes.cross, mouth: LiveMouth.flat),
  '👻': _Trait('ghost', color: Color(0xFFF2F6FF), ghost: true, motion: LiveMotion.float),
  '🔥': _Trait('fire', effect: LiveEffect.flames, motion: LiveMotion.jump),
  '❤️': _Trait('heart', color: Color(0xFFFF8FB8), effect: LiveEffect.hearts, motion: LiveMotion.pulse),
  '💖': _Trait('sparkle_heart', color: Color(0xFFFF8FB8), effect: LiveEffect.hearts),
  '✨': _Trait('sparkles', effect: LiveEffect.sparkles),
  '🎉': _Trait('tada', effect: LiveEffect.confetti, motion: LiveMotion.jump),
  '☕': _Trait('coffee', effect: LiveEffect.coffee),
  '💰': _Trait('money_bag', effect: LiveEffect.coins),
  '🚀': _Trait('rocket', effect: LiveEffect.rocket, motion: LiveMotion.float),
  '💪': _Trait('muscle', effect: LiveEffect.muscles, motion: LiveMotion.jump),
  '👍': _Trait('thumbs_up', effect: LiveEffect.thumbs),
  '💤': _Trait('zzz', effect: LiveEffect.snooze, motion: LiveMotion.float),
  '❓': _Trait('question', effect: LiveEffect.question),
  '😈': _Trait('devil', color: Color(0xFFB17CFF), eyes: LiveEyes.angry, mouth: LiveMouth.grin, effect: LiveEffect.flames),
  '🐸': _Trait('frog', color: Color(0xFF7DD86A)),
  '🌈': _Trait('rainbow', color: Color(0xFFC7A6FF), effect: LiveEffect.sparkles),
  '🍕': _Trait('pizza', color: Color(0xFFFFB861)),
};

final Map<String, String> _byKey = {for (final entry in _traits.entries) entry.value.key: entry.key};

const _prefix = 'mix_';

const _drawn = {'heart', 'joy', 'heart_eyes', 'fire', 'sob', 'cool', 'thinking', 'skull', 'sparkles', 'partying', 'ghost', 'angry', 'money_face', 'sleeping'};

String? _picture(String a, String b) {
  if (a == b || !_drawn.contains(a) || !_drawn.contains(b)) return null;
  final pair = [a, b]..sort();
  return 'assets/emoji_mix/${pair.join('__')}.webp';
}

class EmojiMix {
  const EmojiMix._();

  static Iterable<String> get emojis => _traits.keys;

  static String? _normal(String emoji) {
    if (_traits.containsKey(emoji)) return emoji;
    final bare = emoji.replaceAll('️', '');
    for (final key in _traits.keys) {
      if (key.replaceAll('️', '') == bare) return key;
    }
    return null;
  }

  static bool knows(String emoji) => _normal(emoji) != null;

  static String? idFor(String a, String b) {
    final first = _normal(a);
    final second = _normal(b);
    if (first == null || second == null) return null;
    return '$_prefix${_traits[first]!.key}__${_traits[second]!.key}';
  }

  static BuiltinSticker? sticker(String id) {
    if (!id.startsWith(_prefix)) return null;
    final parts = id.substring(_prefix.length).split('__');
    if (parts.length != 2) return null;
    final first = _byKey[parts[0]];
    final second = _byKey[parts[1]];
    if (first == null || second == null) return null;
    final a = _traits[first]!;
    final b = _traits[second]!;
    final look = LiveLook(
      body: a.color ?? b.color ?? _yellow,
      eyes: a.eyes ?? b.eyes ?? LiveEyes.dot,
      mouth: b.mouth ?? a.mouth ?? LiveMouth.smile,
      effect: b.effect ?? a.effect ?? LiveEffect.none,
      motion: b.motion ?? a.motion ?? LiveMotion.bob,
      shape: a.ghost || b.ghost ? LiveShape.ghost : LiveShape.face,
    );
    return BuiltinSticker(
      id: id,
      emoji: first,
      text: '',
      color: look.body!,
      style: StickerStyle.live,
      name: tx(en: 'Mix $first + $second', pt: 'Mistura $first + $second', es: 'Mezcla $first + $second'),
      look: look,
      picture: _picture(a.key, b.key),
    );
  }
}
