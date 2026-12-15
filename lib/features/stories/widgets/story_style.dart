import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/time/network_clock.dart';

class StoryStyle {
  static const backgrounds = [
    Color(0xFF0D1117),
    Color(0xFF1A0B2E),
    Color(0xFF06283D),
    Color(0xFF1B262C),
    Color(0xFF2C061F),
    Color(0xFF003049),
    Color(0xFF0B291A),
    Color(0xFF3D1406),
    Color(0xFF000000),
  ];

  static const aligns = [TextAlign.center, TextAlign.left, TextAlign.right];

  static Color background(int index) => backgrounds[index < backgrounds.length ? index : 0];

  static TextAlign align(int index) => aligns[index < aligns.length ? index : 0];

  static String alignName(int index) => switch (index) {
    1 => tx(en: 'Left', pt: 'Esquerda', es: 'Izquierda'),
    2 => tx(en: 'Right', pt: 'Direita', es: 'Derecha'),
    _ => tx(en: 'Center', pt: 'Centro', es: 'Centro'),
  };

  static const fontCount = 5;

  static String fontName(int index) => switch (index) {
    1 => 'Bebas Neue',
    2 => 'Playfair Display',
    3 => 'Caveat',
    4 => 'Orbitron',
    _ => 'Roboto',
  };

  static TextStyle text(int font, double size) {
    final base = TextStyle(
      color: Colors.white,
      fontSize: size,
      fontWeight: FontWeight.bold,
      height: 1.35,
      shadows: const [Shadow(color: Colors.black54, blurRadius: 6)],
    );
    return switch (font) {
      1 => base.copyWith(fontFamily: 'BebasNeue', fontSize: size * 1.15, letterSpacing: 1.5, fontFamilyFallback: const ['Impact', 'sans-serif']),
      2 => base.copyWith(fontFamily: 'PlayfairDisplay', fontFamilyFallback: const ['Georgia', 'Times New Roman', 'Noto Serif']),
      3 => base.copyWith(fontFamily: 'Caveat', fontSize: size * 1.15, fontWeight: FontWeight.w600, fontFamilyFallback: const ['cursive']),
      4 => base.copyWith(
        fontFamily: 'Orbitron',
        fontFamilyFallback: const ['monospace', 'Courier New', 'Noto Sans Mono'],
        letterSpacing: 1.2,
        shadows: const [Shadow(color: Color(0xFF00E5FF), blurRadius: 12)],
      ),
      _ => base.copyWith(fontFamily: 'Roboto'),
    };
  }

  static const filterCount = 6;

  static String filterName(int index) => switch (index) {
    1 => tx(en: 'B&W', pt: 'P&B', es: 'B/N'),
    2 => tx(en: 'Sepia', pt: 'Sépia', es: 'Sepia'),
    3 => 'Cyberpunk',
    4 => 'Vintage',
    5 => 'Noir',
    _ => 'Normal',
  };

  static ColorFilter? filter(int index) => switch (index) {
    1 => const ColorFilter.matrix([0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0, 0, 0, 1, 0]),
    2 => const ColorFilter.matrix([0.393, 0.769, 0.189, 0, 0, 0.349, 0.686, 0.168, 0, 0, 0.272, 0.534, 0.131, 0, 0, 0, 0, 0, 1, 0]),
    3 => const ColorFilter.matrix([1.2, 0, 0.2, 0, 0, 0, 1.4, 0.4, 0, 0, 0.2, 0, 1.6, 0, 0, 0, 0, 0, 1, 0]),
    4 => const ColorFilter.matrix([0.9, 0.5, 0.1, 0, 0, 0.3, 0.8, 0.1, 0, 0, 0.2, 0.3, 0.5, 0, 0, 0, 0, 0, 1, 0]),
    5 => const ColorFilter.matrix([1.5, 1.5, 1.5, 0, -120, 1.5, 1.5, 1.5, 0, -120, 1.5, 1.5, 1.5, 0, -120, 0, 0, 0, 1, 0]),
    _ => null,
  };

  static Widget filtered(int index, Widget child) {
    final value = filter(index);
    return value == null ? child : ColorFiltered(colorFilter: value, child: child);
  }

  static String age(DateTime at, {DateTime? now}) {
    final current = now ?? NetworkClock.now();
    final difference = current.difference(at);
    String two(int value) => value.toString().padLeft(2, '0');
    final clock = '${two(at.hour)}:${two(at.minute)}';
    if (difference.inMinutes < 1) return tx(en: 'Just now', pt: 'Agora mesmo', es: 'Justo ahora');
    if (difference.inMinutes < 60) {
      return tx(en: '${difference.inMinutes} min ago', pt: 'Há ${difference.inMinutes} min', es: 'Hace ${difference.inMinutes} min');
    }
    final today = DateTime(current.year, current.month, current.day);
    if (!at.isBefore(today)) return tx(en: 'Today at $clock', pt: 'Hoje às $clock', es: 'Hoy a las $clock');
    return tx(en: 'Yesterday at $clock', pt: 'Ontem às $clock', es: 'Ayer a las $clock');
  }
}
