import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../settings/providers/appearance_provider.dart';

class ChatBackdrops {
  ChatBackdrops._();

  static const presets = [
    'none',
    'aurora',
    'sunset',
    'ocean',
    'candy',
    'forest',
    'lava',
    'graphite',
    'neon_grid',
    'dots',
    'waves',
    'hexagons',
    'circuit',
    'rain',
    'bubbles',
    'confetti',
    'stars',
    'ghosts',
    'hearts',
    'cats',
    'flowers',
    'music',
  ];

  static bool isFile(String id) => id.startsWith('file:');

  static String fileOf(String id) => id.substring(5);

  static String label(String id) => switch (id) {
    'none' => tx(en: 'None', pt: 'Nenhum', es: 'Ninguno'),
    'aurora' => tx(en: 'Aurora', pt: 'Aurora', es: 'Aurora'),
    'sunset' => tx(en: 'Sunset', pt: 'Pôr do sol', es: 'Atardecer'),
    'ocean' => tx(en: 'Ocean', pt: 'Oceano', es: 'Océano'),
    'candy' => tx(en: 'Candy', pt: 'Algodão-doce', es: 'Algodón de azúcar'),
    'neon_grid' => tx(en: 'Neon grid', pt: 'Grade neon', es: 'Cuadrícula neón'),
    'dots' => tx(en: 'Dots', pt: 'Bolinhas', es: 'Puntos'),
    'ghosts' => tx(en: 'Ghosts', pt: 'Fantasminhas', es: 'Fantasmitas'),
    'stars' => tx(en: 'Starry sky', pt: 'Céu estrelado', es: 'Cielo estrellado'),
    'hearts' => tx(en: 'Hearts', pt: 'Corações', es: 'Corazones'),
    'forest' => tx(en: 'Forest', pt: 'Floresta', es: 'Bosque'),
    'lava' => tx(en: 'Lava', pt: 'Lava', es: 'Lava'),
    'graphite' => tx(en: 'Graphite', pt: 'Grafite', es: 'Grafito'),
    'waves' => tx(en: 'Waves', pt: 'Ondas', es: 'Olas'),
    'hexagons' => tx(en: 'Honeycomb', pt: 'Colmeia', es: 'Panal'),
    'circuit' => tx(en: 'Circuit', pt: 'Circuito', es: 'Circuito'),
    'rain' => tx(en: 'Digital rain', pt: 'Chuva digital', es: 'Lluvia digital'),
    'bubbles' => tx(en: 'Bubbles', pt: 'Bolhas', es: 'Burbujas'),
    'confetti' => tx(en: 'Confetti', pt: 'Confete', es: 'Confeti'),
    'cats' => tx(en: 'Cats', pt: 'Gatinhos', es: 'Gatitos'),
    'flowers' => tx(en: 'Flowers', pt: 'Flores', es: 'Flores'),
    'music' => tx(en: 'Music', pt: 'Música', es: 'Música'),
    _ => tx(en: 'My photo', pt: 'Minha foto', es: 'Mi foto'),
  };
}

class ChatBackdrop extends StatelessWidget {
  const ChatBackdrop({super.key, required this.background, required this.dim, required this.child});

  final String background;
  final double dim;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (background == 'none') return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(child: BackdropArt(id: background)),
        if (dim > 0)
          Positioned.fill(
            child: ColoredBox(color: AppColors.chatBackground.withValues(alpha: dim)),
          ),
        child,
      ],
    );
  }
}

class BackdropArt extends StatelessWidget {
  const BackdropArt({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    if (ChatBackdrops.isFile(id)) {
      final path = ChatBackdrops.fileOf(id);
      Widget fallback(BuildContext context, Object error, StackTrace? stack) => ColoredBox(color: AppColors.chatBackground);
      return kIsWeb ? Image.network(path, fit: BoxFit.cover, errorBuilder: fallback) : Image.file(File(path), fit: BoxFit.cover, errorBuilder: fallback);
    }
    if (id == 'none') return ColoredBox(color: AppColors.chatBackground);
    return RepaintBoundary(child: CustomPaint(painter: _BackdropPainter(id, AppColors.palette, AppColors.accent)));
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.id, this.palette, this.accent);

  final String id;
  final AppPalette palette;
  final Color accent;

  List<Color> get _gradient {
    final light = palette.isLight;
    return switch (id) {
      'aurora' => light ? const [Color(0xFFD9FFF5), Color(0xFFE3E4FF), Color(0xFFF7E3FF)] : const [Color(0xFF032A2E), Color(0xFF0B1E4A), Color(0xFF2A0F45)],
      'sunset' => light ? const [Color(0xFFFFE7C7), Color(0xFFFFD3D8), Color(0xFFE9D7FF)] : const [Color(0xFF3A1230), Color(0xFF5A1E2A), Color(0xFF1C1033)],
      'ocean' => light ? const [Color(0xFFD7F1FF), Color(0xFFCFE3FF), Color(0xFFE6F7F5)] : const [Color(0xFF021B2E), Color(0xFF06324A), Color(0xFF041422)],
      'candy' => light ? const [Color(0xFFFFE0F0), Color(0xFFE2F0FF), Color(0xFFFFF6D9)] : const [Color(0xFF3B1037), Color(0xFF12284A), Color(0xFF3A2A10)],
      'forest' => light ? const [Color(0xFFE2F5E1), Color(0xFFD3EDD9), Color(0xFFF1F7DA)] : const [Color(0xFF07200F), Color(0xFF0E3320), Color(0xFF14281A)],
      'lava' => light ? const [Color(0xFFFFE3D1), Color(0xFFFFD0C4), Color(0xFFFFEBC2)] : const [Color(0xFF2E0705), Color(0xFF4A120A), Color(0xFF2B0A1C)],
      'graphite' => light ? const [Color(0xFFF1F2F4), Color(0xFFE2E4E8)] : const [Color(0xFF16181C), Color(0xFF24272D)],
      _ => [palette.chatBackground, Color.lerp(palette.chatBackground, accent, 0.08)!],
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _gradient).createShader(rect));
    final ink = palette.isLight ? Colors.black : Colors.white;
    switch (id) {
      case 'aurora':
        for (var i = 0; i < 3; i++) {
          final center = Offset(size.width * (0.2 + i * 0.3), size.height * (0.25 + (i.isEven ? 0.1 : 0.4)));
          final radius = size.shortestSide * 0.6;
          final color = [const Color(0xFF00E5FF), const Color(0xFFB45CFF), const Color(0xFF00E676)][i];
          canvas.drawCircle(
            center,
            radius,
            Paint()
              ..shader = RadialGradient(
                colors: [
                  color.withValues(alpha: palette.isLight ? 0.18 : 0.22),
                  color.withValues(alpha: 0),
                ],
              ).createShader(Rect.fromCircle(center: center, radius: radius)),
          );
        }
      case 'neon_grid':
        final line = Paint()
          ..color = accent.withValues(alpha: palette.isLight ? 0.18 : 0.14)
          ..strokeWidth = 1;
        const step = 36.0;
        for (var x = 0.0; x < size.width; x += step) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
        }
        for (var y = 0.0; y < size.height; y += step) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
        }
      case 'dots':
        final dot = Paint()..color = ink.withValues(alpha: 0.07);
        const step = 22.0;
        for (var y = 0.0; y < size.height; y += step) {
          final shift = (y / step).round().isEven ? 0.0 : step / 2;
          for (var x = shift; x < size.width; x += step) {
            canvas.drawCircle(Offset(x, y), 2.2, dot);
          }
        }
      case 'stars':
        final random = math.Random(7);
        final star = Paint();
        final count = (size.width * size.height / 2600).clamp(40, 900).round();
        for (var i = 0; i < count; i++) {
          final radius = random.nextDouble() * 1.4 + 0.3;
          star.color = (palette.isLight ? const Color(0xFF3D5A99) : Colors.white).withValues(alpha: random.nextDouble() * 0.5 + 0.15);
          canvas.drawCircle(Offset(random.nextDouble() * size.width, random.nextDouble() * size.height), radius, star);
        }
      case 'waves':
        final wave = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = accent.withValues(alpha: palette.isLight ? 0.2 : 0.16);
        for (var y = 0.0; y < size.height + 40; y += 28) {
          final path = Path()..moveTo(0, y);
          for (var x = 0.0; x <= size.width; x += 8) {
            path.lineTo(x, y + math.sin((x / 60) + y / 40) * 8);
          }
          canvas.drawPath(path, wave);
        }
      case 'hexagons':
        final hex = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = ink.withValues(alpha: 0.08);
        const radius = 20.0;
        final width = math.sqrt(3) * radius;
        for (var row = 0; row * radius * 1.5 < size.height + radius * 2; row++) {
          for (var column = 0; column * width < size.width + width; column++) {
            final center = Offset(column * width + (row.isOdd ? width / 2 : 0), row * radius * 1.5);
            final path = Path();
            for (var k = 0; k < 6; k++) {
              final angle = math.pi / 180 * (60 * k - 30);
              final point = center + Offset(math.cos(angle), math.sin(angle)) * radius;
              k == 0 ? path.moveTo(point.dx, point.dy) : path.lineTo(point.dx, point.dy);
            }
            canvas.drawPath(path..close(), hex);
          }
        }
      case 'circuit':
        final random = math.Random(5);
        final trace = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = accent.withValues(alpha: palette.isLight ? 0.24 : 0.18);
        final pad = Paint()..color = accent.withValues(alpha: palette.isLight ? 0.32 : 0.26);
        const step = 32.0;
        for (var y = step / 2; y < size.height; y += step) {
          for (var x = step / 2; x < size.width; x += step) {
            if (random.nextDouble() > 0.45) continue;
            final start = Offset(x, y);
            final horizontal = random.nextBool();
            final length = step * (1 + random.nextInt(3));
            final bend = horizontal ? start + Offset(length, 0) : start + Offset(0, length);
            final end = bend + (horizontal ? Offset(0, step * (random.nextBool() ? 1 : -1)) : Offset(step, 0));
            canvas.drawPath(
              Path()
                ..moveTo(start.dx, start.dy)
                ..lineTo(bend.dx, bend.dy)
                ..lineTo(end.dx, end.dy),
              trace,
            );
            canvas.drawCircle(start, 2.6, pad);
            canvas.drawCircle(end, 2.6, pad);
          }
        }
      case 'rain':
        final random = math.Random(3);
        final drop = Paint()..strokeWidth = 1.6;
        for (var x = 6.0; x < size.width; x += 14) {
          var y = -random.nextDouble() * 200;
          while (y < size.height) {
            final length = 20 + random.nextDouble() * 60;
            drop.shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                accent.withValues(alpha: 0),
                accent.withValues(alpha: palette.isLight ? 0.3 : 0.24),
              ],
            ).createShader(Rect.fromLTWH(x, y, 1, length));
            canvas.drawLine(Offset(x, y), Offset(x, y + length), drop);
            y += length + 30 + random.nextDouble() * 120;
          }
        }
      case 'bubbles':
        final random = math.Random(9);
        final count = (size.width * size.height / 9000).clamp(12, 260).round();
        for (var i = 0; i < count; i++) {
          final center = Offset(random.nextDouble() * size.width, random.nextDouble() * size.height);
          final radius = 6 + random.nextDouble() * 26;
          canvas.drawCircle(center, radius, Paint()..color = accent.withValues(alpha: 0.05 + random.nextDouble() * 0.06));
          canvas.drawCircle(
            center,
            radius,
            Paint()
              ..style = PaintingStyle.stroke
              ..color = ink.withValues(alpha: 0.08),
          );
        }
      case 'confetti':
        final random = math.Random(13);
        const colors = [Color(0xFF00E5FF), Color(0xFFFF4FA3), Color(0xFFFFEA00), Color(0xFF00E676), Color(0xFFB388FF), Color(0xFFFF9100)];
        final count = (size.width * size.height / 3200).clamp(30, 700).round();
        for (var i = 0; i < count; i++) {
          canvas.save();
          canvas.translate(random.nextDouble() * size.width, random.nextDouble() * size.height);
          canvas.rotate(random.nextDouble() * math.pi);
          canvas.drawRRect(
            RRect.fromRectAndRadius(const Rect.fromLTWH(-4, -1.6, 8, 3.2), const Radius.circular(1.2)),
            Paint()..color = colors[random.nextInt(colors.length)].withValues(alpha: palette.isLight ? 0.45 : 0.35),
          );
          canvas.restore();
        }
      case 'ghosts' || 'hearts' || 'cats' || 'flowers' || 'music':
        final glyph = switch (id) {
          'ghosts' => '👻',
          'hearts' => '💜',
          'cats' => '🐱',
          'flowers' => '🌸',
          _ => '🎵',
        };
        final random = math.Random(11);
        const step = 84.0;
        canvas.saveLayer(rect, Paint()..color = Colors.white.withValues(alpha: palette.isLight ? 0.42 : 0.3));
        for (var y = 0.0; y < size.height + step; y += step) {
          for (var x = 0.0; x < size.width + step; x += step) {
            final painter = TextPainter(
              text: TextSpan(
                text: glyph,
                style: TextStyle(fontSize: 22 + random.nextDouble() * 10, color: ink.withValues(alpha: 0.12)),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            canvas.save();
            canvas.translate(x + random.nextDouble() * 30, y + random.nextDouble() * 30);
            canvas.rotate((random.nextDouble() - 0.5) * 0.8);
            painter.paint(canvas, Offset.zero);
            canvas.restore();
          }
        }
        canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.id != id || old.palette != palette || old.accent != accent;
}

class ConversationStyle extends InheritedWidget {
  const ConversationStyle({super.key, required this.font, required this.bubble, required super.child});

  final AppFont font;
  final Color? bubble;

  static ConversationStyle? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ConversationStyle>();

  @override
  bool updateShouldNotify(ConversationStyle old) => old.font != font || old.bubble != bubble;
}

class StyledConversation extends ConsumerWidget {
  const StyledConversation({super.key, required this.peerId, required this.child});

  final String peerId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    final friend = appearance.friend(peerId);
    final font = appearance.fontFor(peerId);
    Widget content = ConversationStyle(font: font, bubble: friend.bubble, child: child);
    if (friend.font != null) {
      content = DefaultTextStyle.merge(
        style: TextStyle(fontFamily: font.family),
        child: content,
      );
    }
    return ChatBackdrop(background: appearance.backgroundFor(peerId), dim: appearance.backgroundDim, child: content);
  }
}
