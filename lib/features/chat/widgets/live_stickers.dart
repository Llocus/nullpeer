import 'dart:math' as math;

import 'package:flutter/material.dart';

enum LiveEyes { dot, happy, sleepy, hearts, cross, wide, money, side, shades, angry, wink, sparkle }

enum LiveMouth { smile, grin, laugh, frown, open, flat, smirk, wobbly, tongue }

enum LiveEffect { none, hearts, joyTears, tears, steam, sparkles, confetti, snooze, question, alarm, coffee, flames, coins, halo, thumbs, hug, rocket, muscles }

enum LiveMotion { bob, shake, jump, sway, pulse, float }

enum LiveShape { ghost, face }

enum LiveHat { none, bandana, beanie, party, crown, headphones }

class LiveLook {
  const LiveLook({
    this.body,
    this.character,
    this.eyes = LiveEyes.dot,
    this.mouth = LiveMouth.smile,
    this.effect = LiveEffect.none,
    this.motion = LiveMotion.bob,
    this.blush = true,
    this.captionColor,
    this.shape = LiveShape.ghost,
    this.hat = LiveHat.none,
    this.prop,
  });

  final Color? body;
  final String? character;
  final LiveEyes eyes;
  final LiveMouth mouth;
  final LiveEffect effect;
  final LiveMotion motion;
  final bool blush;
  final Color? captionColor;
  final LiveShape shape;
  final LiveHat hat;
  final String? prop;
}

class LiveStickerArt extends StatefulWidget {
  const LiveStickerArt({super.key, required this.look, required this.caption, this.size = 120});

  final LiveLook look;
  final String caption;
  final double size;

  @override
  State<LiveStickerArt> createState() => _LiveStickerArtState();
}

class _LiveStickerArtState extends State<LiveStickerArt> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _clock
        ..stop()
        ..value = 0.3;
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: widget.size,
      child: CustomPaint(
        painter: _LivePainter(look: widget.look, caption: widget.caption, clock: _clock, font: DefaultTextStyle.of(context).style),
      ),
    ),
  );
}

class IllustratedSticker extends StatefulWidget {
  const IllustratedSticker({super.key, required this.asset, this.size = 120});

  final String asset;
  final double size;

  @override
  State<IllustratedSticker> createState() => _IllustratedStickerState();
}

class _IllustratedStickerState extends State<IllustratedSticker> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 2200 + widget.asset.hashCode % 600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, child) {
          final phase = _clock.value * 2 * math.pi;
          final hop = math.sin(phase).abs();
          return Transform(
            alignment: Alignment.bottomCenter,
            transform: Matrix4.identity()
              ..translateByDouble(0, -hop * widget.size * 0.035, 0, 1)
              ..rotateZ(math.sin(phase * 0.5) * 0.035)
              ..scaleByDouble(1 + (1 - hop) * 0.015, 1 - (1 - hop) * 0.02, 1, 1),
            child: child,
          );
        },
        child: Image.asset(
          widget.asset,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          cacheWidth: (widget.size * MediaQuery.devicePixelRatioOf(context)).round().clamp(64, 512),
        ),
      ),
    ),
  );
}

class _LivePainter extends CustomPainter {
  _LivePainter({required this.look, required this.caption, required this.clock, required TextStyle font})
    : _font = TextStyle(fontFamily: font.fontFamily, fontFamilyFallback: font.fontFamilyFallback),
      super(repaint: clock);

  final TextStyle _font;

  final LiveLook look;
  final String caption;
  final Animation<double> clock;

  static const _outline = Color(0xFF0B0F17);
  static const _confetti = [Color(0xFFFF2A6D), Color(0xFF00E5FF), Color(0xFFFFE600), Color(0xFF05FFA1), Color(0xFFBD00FF), Color(0xFFFF8A00)];

  double get t => clock.value;

  double _wave(double speed, [double offset = 0]) => math.sin((t * speed + offset) * 2 * math.pi);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    canvas.save();
    _effectBehind(canvas, s);
    canvas.save();
    _applyMotion(canvas, s);
    if (look.character case final character?) {
      _character(canvas, s, character);
    } else if (look.shape == LiveShape.face) {
      _round(canvas, s);
    } else {
      _ghost(canvas, s);
    }
    canvas.restore();
    _effectFront(canvas, s);
    if (caption.isNotEmpty) _caption(canvas, s);
    canvas.restore();
  }

  void _applyMotion(Canvas canvas, double s) {
    final pivot = Offset(s * 0.5, s * 0.5);
    switch (look.motion) {
      case LiveMotion.bob:
        canvas.translate(0, _wave(1) * s * 0.025);
      case LiveMotion.float:
        canvas.translate(_wave(0.5) * s * 0.015, _wave(1) * s * 0.035);
      case LiveMotion.shake:
        canvas.translate(_wave(6) * s * 0.018, 0);
        _rotate(canvas, pivot, _wave(6, 0.25) * 0.05);
      case LiveMotion.jump:
        final hop = _wave(1).abs();
        canvas.translate(0, -hop * s * 0.06);
        _scaleAround(canvas, Offset(s * 0.5, s * 0.78), 1 + (1 - hop) * 0.04, 1 - (1 - hop) * 0.05);
      case LiveMotion.sway:
        _rotate(canvas, Offset(s * 0.5, s * 0.78), _wave(1) * 0.09);
      case LiveMotion.pulse:
        final beat = math.pow(_wave(2).abs(), 3).toDouble();
        _scaleAround(canvas, pivot, 1 + beat * 0.07, 1 + beat * 0.07);
    }
  }

  void _rotate(Canvas canvas, Offset pivot, double angle) {
    canvas
      ..translate(pivot.dx, pivot.dy)
      ..rotate(angle)
      ..translate(-pivot.dx, -pivot.dy);
  }

  void _scaleAround(Canvas canvas, Offset pivot, double sx, double sy) {
    canvas
      ..translate(pivot.dx, pivot.dy)
      ..scale(sx, sy)
      ..translate(-pivot.dx, -pivot.dy);
  }

  static const _silhouette = [
    [0.4542, 0.025, 0.3782, 0.0662, 0.316, 0.131],
    [0.2435, 0.2075, 0.2196, 0.2858, 0.2189, 0.4425],
    [0.2182, 0.5652, 0.2079, 0.6121, 0.171, 0.6699],
    [0.158, 0.6904, 0.1341, 0.7174, 0.1176, 0.7296],
    [0.0862, 0.754, 0.0274, 0.7829, 0.0103, 0.7829],
    [0.0048, 0.7829, 0.0, 0.7855, 0.0, 0.7893],
    [0.0, 0.8035, 0.0616, 0.8632, 0.0985, 0.885],
    [0.1354, 0.9062, 0.1436, 0.9082, 0.199, 0.9101],
    [0.2415, 0.912, 0.2688, 0.9094, 0.2914, 0.9024],
    [0.3019, 0.8992, 0.3124, 0.896, 0.3228, 0.8927],
    [0.3333, 0.9002, 0.3438, 0.9077, 0.3543, 0.9152],
    [0.4316, 0.9705, 0.5315, 1.0, 0.6176, 0.9917],
    [0.7975, 0.9756, 0.9337, 0.8439, 0.9822, 0.6384],
    [1.0, 0.5633, 1.0, 0.368, 0.9822, 0.3012],
    [0.9514, 0.1843, 0.8858, 0.1021, 0.7804, 0.045],
    [0.7244, 0.0154, 0.6122, 0.0, 0.5369, 0.0122],
  ];

  static const _navyTop = Color(0xFF173A66);
  static const _navyBottom = Color(0xFF08142B);
  static const _neon = [Color(0xFF00E5FF), Color(0xFF00B4D8), Color(0xFF0077B6)];
  static const _rage = [Color(0xFFFF5A5A), Color(0xFFFF2A2A), Color(0xFFB00020)];

  Offset _faceCenter(double s) => _dark ? _at(_box(s), 0.6, 0.42) : Offset(s * 0.5, s * 0.42);

  double _eyeGap(double s) => _dark ? _box(s).width * 1.55 * 0.095 : s * 0.095;

  bool get _dark => look.character == null && look.shape == LiveShape.ghost;

  Rect _box(double s) => caption.isEmpty ? Rect.fromLTWH(s * 0.18, s * 0.16, s * 0.66, s * 0.7) : Rect.fromLTWH(s * 0.22, s * 0.13, s * 0.58, s * 0.6);

  Offset _at(Rect box, double u, double v) => Offset(box.left + box.width * u, box.top + box.height * v);

  Path _ghostPath(Rect box) {
    Offset point(double u, double v) {
      final sway = v > 0.6 ? _wave(1, u) * (v - 0.6) * 0.09 : 0.0;
      return _at(box, u + sway, v);
    }

    final start = point(0.5369, 0.0122);
    final path = Path()..moveTo(start.dx, start.dy);
    for (final segment in _silhouette) {
      final a = point(segment[0], segment[1]);
      final b = point(segment[2], segment[3]);
      final c = point(segment[4], segment[5]);
      path.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
    }
    return path..close();
  }

  List<Color> get _rim => look.effect == LiveEffect.steam ? _rage : _neon;

  void _ghost(Canvas canvas, double s) {
    final box = _box(s);
    final path = _ghostPath(box);
    canvas.drawShadow(path, Colors.black, s * 0.03, false);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.085
        ..strokeJoin = StrokeJoin.round,
    );
    final rim = LinearGradient(begin: Alignment.bottomLeft, end: Alignment.topRight, colors: _rim).createShader(box);
    canvas.drawPath(
      path,
      Paint()
        ..shader = rim
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.045
        ..strokeJoin = StrokeJoin.round
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.012),
    );
    canvas.drawPath(
      path,
      Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_navyTop, _navyBottom]).createShader(box),
    );
    canvas.save();
    canvas.clipPath(path);
    canvas.drawOval(
      Rect.fromCenter(center: _at(box, 0.36, 0.18), width: box.width * 0.22, height: box.height * 0.1),
      Paint()..color = Colors.white.withValues(alpha: 0.18),
    );
    canvas.drawCircle(_at(box, 0.24, 0.3), box.width * 0.025, Paint()..color = Colors.white.withValues(alpha: 0.22));
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..shader = rim
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.03
        ..strokeJoin = StrokeJoin.round,
    );
    _hat(canvas, box);
    _arms(canvas, s, box);
    _face(canvas, s, _at(box, 0.6, 0.42), box.width / s * 1.55);
  }

  void _hat(Canvas canvas, Rect box) {
    final w = box.width;
    switch (look.hat) {
      case LiveHat.none:
        return;
      case LiveHat.bandana:
        final band = Path()
          ..moveTo(_at(box, 0.25, 0.25).dx, _at(box, 0.25, 0.25).dy)
          ..quadraticBezierTo(_at(box, 0.6, 0.1).dx, _at(box, 0.6, 0.1).dy, _at(box, 0.97, 0.22).dx, _at(box, 0.97, 0.22).dy)
          ..lineTo(_at(box, 0.985, 0.33).dx, _at(box, 0.985, 0.33).dy)
          ..quadraticBezierTo(_at(box, 0.6, 0.2).dx, _at(box, 0.6, 0.2).dy, _at(box, 0.23, 0.36).dx, _at(box, 0.23, 0.36).dy)
          ..close();
        final knot = _at(box, 0.22, 0.31);
        final flutter = _wave(2) * w * 0.03;
        final tails = Path()
          ..moveTo(knot.dx, knot.dy)
          ..lineTo(knot.dx - w * 0.22, knot.dy - w * 0.08 + flutter)
          ..lineTo(knot.dx - w * 0.16, knot.dy + w * 0.02)
          ..close()
          ..moveTo(knot.dx, knot.dy)
          ..lineTo(knot.dx - w * 0.2, knot.dy + w * 0.1 - flutter)
          ..lineTo(knot.dx - w * 0.08, knot.dy + w * 0.1)
          ..close();
        final red = Paint()..color = const Color(0xFFE53935);
        final edge = Paint()
          ..color = const Color(0xFF7F0000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.012
          ..strokeJoin = StrokeJoin.round;
        canvas
          ..drawPath(tails, red)
          ..drawPath(tails, edge)
          ..drawPath(band, red)
          ..drawPath(band, edge)
          ..drawCircle(knot, w * 0.045, red)
          ..drawCircle(knot, w * 0.045, edge);
      case LiveHat.beanie:
        final rect = Rect.fromLTRB(box.left + w * 0.27, box.top - w * 0.06, box.right - w * 0.02, box.top + box.height * 0.27);
        final dome = Path()
          ..moveTo(rect.left, rect.bottom)
          ..cubicTo(rect.left, rect.top, rect.right, rect.top, rect.right, rect.bottom)
          ..close();
        canvas.drawPath(dome, Paint()..color = const Color(0xFF2B2F36));
        for (var index = 1; index < 6; index++) {
          final x = rect.left + rect.width * index / 6;
          canvas.drawLine(
            Offset(x, rect.bottom - w * 0.02),
            Offset(x, rect.top + rect.height * 0.45),
            Paint()
              ..color = const Color(0xFF1C1F24)
              ..strokeWidth = w * 0.012,
          );
        }
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(rect.left - w * 0.02, rect.bottom - w * 0.07, rect.right + w * 0.02, rect.bottom + w * 0.03),
            Radius.circular(w * 0.04),
          ),
          Paint()..color = const Color(0xFF3A3F47),
        );
      case LiveHat.party:
        final tip = _at(box, 0.68, -0.2 + _wave(1) * 0.01);
        final cone = Path()
          ..moveTo(_at(box, 0.48, 0.07).dx, _at(box, 0.48, 0.07).dy)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(_at(box, 0.86, 0.1).dx, _at(box, 0.86, 0.1).dy)
          ..close();
        canvas.drawPath(cone, Paint()..color = const Color(0xFFBD00FF));
        canvas.save();
        canvas.clipPath(cone);
        for (var index = 0; index < 5; index++) {
          final y = tip.dy + (box.top + box.height * 0.1 - tip.dy) * index / 4;
          canvas.drawLine(
            Offset(box.left, y),
            Offset(box.right, y - w * 0.06),
            Paint()
              ..color = const Color(0xFFFFE600)
              ..strokeWidth = w * 0.03,
          );
        }
        canvas.restore();
        canvas.drawCircle(tip, w * 0.04, Paint()..color = const Color(0xFF00E5FF));
      case LiveHat.crown:
        final base = box.top + box.height * 0.06;
        final crown = Path()..moveTo(box.left + w * 0.4, base);
        for (final (x, y) in [(0.42, -0.14), (0.53, -0.04), (0.64, -0.18), (0.75, -0.04), (0.86, -0.14), (0.88, 0.0)]) {
          crown.lineTo(box.left + w * x, base + box.height * y);
        }
        crown.close();
        canvas
          ..drawPath(crown, Paint()..color = const Color(0xFFFFC107))
          ..drawPath(
            crown,
            Paint()
              ..color = const Color(0xFFB8860B)
              ..style = PaintingStyle.stroke
              ..strokeWidth = w * 0.012,
          );
        _star(canvas, Offset(box.left + w * 0.64, base - box.height * 0.06), w * 0.04 * (0.8 + _wave(2).abs() * 0.4), Colors.white);
      case LiveHat.headphones:
        final band = Paint()
          ..color = const Color(0xFF2B2F36)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.05
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(
          Rect.fromLTRB(box.left + w * 0.2, box.top - w * 0.04, box.right + w * 0.02, box.top + box.height * 0.6),
          math.pi * 1.05,
          math.pi * 0.9,
          false,
          band,
        );
        final beat = 1 + _wave(2).abs() * 0.08;
        for (final x in [0.21, 1.0]) {
          final cup = RRect.fromRectAndRadius(
            Rect.fromCenter(center: _at(box, x, 0.36), width: w * 0.12 * beat, height: w * 0.2 * beat),
            Radius.circular(w * 0.05),
          );
          canvas
            ..drawRRect(cup, Paint()..color = const Color(0xFF00E5FF))
            ..drawRRect(cup.deflate(w * 0.025), Paint()..color = const Color(0xFF0A1630));
        }
    }
  }

  void _round(Canvas canvas, double s) {
    final center = Offset(s * 0.5, caption.isEmpty ? s * 0.5 : s * 0.44);
    final radius = s * (caption.isEmpty ? 0.4 : 0.34);
    final circle = Path()..addOval(Rect.fromCircle(center: center, radius: radius));
    canvas.drawShadow(circle, Colors.black, s * 0.03, false);
    canvas.drawCircle(center, radius + s * 0.025, Paint()..color = Colors.white);
    final base = _bodyColor;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.4),
          radius: 1.1,
          colors: [Color.lerp(base, Colors.white, 0.45)!, base, Color.lerp(base, Colors.black, 0.3)!],
          stops: const [0, 0.55, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawOval(
      Rect.fromCenter(center: center + Offset(-radius * 0.38, -radius * 0.55), width: radius * 0.45, height: radius * 0.22),
      Paint()..color = Colors.white.withValues(alpha: 0.5),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = _outline.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.014,
    );
    _arms(canvas, s);
    _face(canvas, s, center + Offset(0, -radius * 0.05), radius / (s * 0.28) * 0.95);
  }

  Color get _bodyColor {
    final base = look.body ?? const Color(0xFF7FE7FF);
    if (look.effect != LiveEffect.steam) return base;
    return Color.lerp(base, const Color(0xFFFF2A2A), 0.35 + _wave(2).abs() * 0.25)!;
  }

  void _arms(Canvas canvas, double s, [Rect? box]) {
    final raised = switch (look.effect) {
      LiveEffect.hug => 1.0,
      LiveEffect.muscles || LiveEffect.confetti => 0.6 + _wave(2).abs() * 0.4,
      _ => look.prop != null ? 0.4 : null,
    };
    if (raised == null) return;
    final dark = box != null;
    final fill = Paint()..color = dark ? _navyTop : _bodyColor;
    final edge = Paint()
      ..color = dark ? _rim.first : Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.025;
    final sides = box == null
        ? [(-1.0, Offset(s * 0.17, s * 0.52)), (1.0, Offset(s * 0.83, s * 0.52))]
        : [(-1.0, _at(box, 0.15, 0.55)), (1.0, _at(box, 1.02, 0.5))];
    for (final (side, anchor) in sides) {
      if (look.prop != null && look.effect != LiveEffect.hug && side < 0) continue;
      final center = anchor - Offset(0, s * raised * 0.1);
      final rect = Rect.fromCenter(center: center, width: s * 0.1, height: s * 0.15);
      canvas.save();
      _rotate(canvas, center, side * (0.4 + raised * 0.5));
      canvas
        ..drawOval(rect.inflate(s * 0.02), Paint()..color = Colors.white)
        ..drawOval(rect, fill)
        ..drawOval(rect, edge);
      canvas.restore();
    }
    if (look.prop case final prop?) {
      final hand = sides.last.$2 + Offset(s * 0.05, s * 0.05);
      canvas.save();
      _rotate(canvas, hand, _wave(1) * 0.15);
      _emoji(canvas, prop, hand, s * 0.22);
      canvas.restore();
    }
  }

  void _character(Canvas canvas, double s, String character) {
    final glow = look.body ?? const Color(0xFF00E5FF);
    canvas.drawCircle(
      Offset(s * 0.5, s * 0.42),
      s * 0.3,
      Paint()
        ..shader = RadialGradient(colors: [glow.withValues(alpha: 0.55), glow.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: Offset(s * 0.5, s * 0.42), radius: s * 0.3)),
    );
    _emoji(canvas, character, Offset(s * 0.5, s * 0.42), s * 0.4);
  }

  void _emoji(Canvas canvas, String emoji, Offset center, double size, {double opacity = 1}) {
    final painter = TextPainter(
      text: TextSpan(
        text: emoji,
        style: _font.copyWith(
          fontSize: size,
          color: Colors.white.withValues(alpha: opacity),
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  }

  void _face(Canvas canvas, double s, Offset center, double scale) {
    final unit = s * scale;
    final left = center + Offset(-unit * 0.095, 0);
    final right = center + Offset(unit * 0.095, 0);
    if (look.blush) {
      final blush = Paint()..color = const Color(0xFFFF5C8A).withValues(alpha: 0.55);
      canvas
        ..drawOval(Rect.fromCenter(center: center + Offset(-unit * 0.16, unit * 0.075), width: unit * 0.08, height: unit * 0.045), blush)
        ..drawOval(Rect.fromCenter(center: center + Offset(unit * 0.16, unit * 0.075), width: unit * 0.08, height: unit * 0.045), blush);
    }
    _eyes(canvas, unit, left, right);
    _mouth(canvas, unit, center + Offset(0, unit * 0.1));
  }

  Color get _inkColor => _dark ? const Color(0xFFE8FBFF) : _outline;

  Paint _ink(double unit, [double width = 0.022]) => Paint()
    ..color = _inkColor
    ..style = PaintingStyle.stroke
    ..strokeWidth = unit * width
    ..strokeCap = StrokeCap.round;

  void _eyes(Canvas canvas, double unit, Offset left, Offset right) {
    final ink = Paint()..color = _inkColor;
    final blink = (t % 0.5) > 0.47;
    switch (look.eyes) {
      case LiveEyes.dot || LiveEyes.angry || LiveEyes.wink:
        for (final (index, eye) in [left, right].indexed) {
          if (look.eyes == LiveEyes.wink && index == 1) {
            canvas.drawArc(Rect.fromCenter(center: eye, width: unit * 0.07, height: unit * 0.05), math.pi, math.pi, false, _ink(unit));
            continue;
          }
          final closed = blink && look.eyes == LiveEyes.dot;
          if (_dark) {
            if (closed) {
              canvas.drawLine(eye - Offset(unit * 0.035, 0), eye + Offset(unit * 0.035, 0), _ink(unit));
              continue;
            }
            final white = Rect.fromCenter(center: eye, width: unit * 0.1, height: unit * 0.125);
            canvas
              ..drawOval(white, Paint()..color = Colors.white)
              ..drawOval(
                white,
                Paint()
                  ..color = _outline
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = unit * 0.008,
              )
              ..drawCircle(eye + Offset(unit * 0.01, unit * 0.012), unit * 0.033, Paint()..color = _outline)
              ..drawCircle(eye + Offset(unit * 0.021, -unit * 0.004), unit * 0.012, Paint()..color = Colors.white);
            continue;
          }
          final height = closed ? unit * 0.01 : unit * 0.07;
          canvas.drawOval(Rect.fromCenter(center: eye, width: unit * 0.055, height: height), ink);
          if (!blink) canvas.drawCircle(eye + Offset(unit * 0.01, -unit * 0.015), unit * 0.012, Paint()..color = Colors.white);
        }
        if (look.eyes == LiveEyes.angry) {
          canvas
            ..drawLine(left + Offset(-unit * 0.04, -unit * 0.07), left + Offset(unit * 0.035, -unit * 0.045), _ink(unit, 0.025))
            ..drawLine(right + Offset(unit * 0.04, -unit * 0.07), right + Offset(-unit * 0.035, -unit * 0.045), _ink(unit, 0.025));
        }
      case LiveEyes.happy:
        for (final eye in [left, right]) {
          canvas.drawArc(Rect.fromCenter(center: eye + Offset(0, unit * 0.01), width: unit * 0.07, height: unit * 0.06), math.pi, math.pi, false, _ink(unit));
        }
      case LiveEyes.sleepy:
        for (final eye in [left, right]) {
          canvas.drawArc(Rect.fromCenter(center: eye, width: unit * 0.07, height: unit * 0.04), 0, math.pi, false, _ink(unit));
        }
      case LiveEyes.hearts:
        final beat = 1 + _wave(2).abs() * 0.25;
        for (final eye in [left, right]) {
          _heart(canvas, eye, unit * 0.075 * beat, const Color(0xFFFF2A6D));
        }
      case LiveEyes.cross:
        for (final eye in [left, right]) {
          final d = unit * 0.028;
          canvas
            ..drawLine(eye + Offset(-d, -d), eye + Offset(d, d), _ink(unit))
            ..drawLine(eye + Offset(d, -d), eye + Offset(-d, d), _ink(unit));
        }
      case LiveEyes.wide:
        for (final eye in [left, right]) {
          canvas
            ..drawCircle(eye, unit * 0.05, Paint()..color = Colors.white)
            ..drawCircle(eye, unit * 0.05, _ink(unit, 0.012))
            ..drawCircle(eye + Offset(_wave(3) * unit * 0.01, 0), unit * 0.017, Paint()..color = _outline);
        }
      case LiveEyes.money:
        for (final eye in [left, right]) {
          _text(canvas, r'$', eye, unit * 0.11, _dark ? const Color(0xFF3DFF8C) : const Color(0xFF0E8F3A), weight: FontWeight.w900);
        }
      case LiveEyes.side:
        final glance = unit * 0.015 + _wave(0.5) * unit * 0.01;
        for (final eye in [left, right]) {
          canvas
            ..drawOval(Rect.fromCenter(center: eye, width: unit * 0.075, height: unit * 0.05), Paint()..color = Colors.white)
            ..drawOval(Rect.fromCenter(center: eye, width: unit * 0.075, height: unit * 0.05), _ink(unit, 0.01))
            ..drawCircle(eye + Offset(glance, unit * 0.005), unit * 0.016, Paint()..color = _outline)
            ..drawLine(eye + Offset(-unit * 0.045, -unit * 0.012), eye + Offset(unit * 0.045, -unit * 0.012), _ink(unit, 0.018));
        }
      case LiveEyes.shades:
        final y = left.dy - unit * 0.005;
        final lens = Paint()..color = const Color(0xFF111111);
        canvas
          ..drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(left.dx, y), width: unit * 0.12, height: unit * 0.075), Radius.circular(unit * 0.02)),
            lens,
          )
          ..drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(right.dx, y), width: unit * 0.12, height: unit * 0.075), Radius.circular(unit * 0.02)),
            lens,
          )
          ..drawLine(Offset(left.dx, y - unit * 0.025), Offset(right.dx, y - unit * 0.025), _ink(unit, 0.018))
          ..drawLine(
            Offset(left.dx - unit * 0.035, y - unit * 0.02),
            Offset(left.dx - unit * 0.005, y - unit * 0.02),
            Paint()
              ..color = Colors.white.withValues(alpha: 0.7)
              ..strokeWidth = unit * 0.01,
          );
      case LiveEyes.sparkle:
        for (final eye in [left, right]) {
          if (_dark) canvas.drawOval(Rect.fromCenter(center: eye, width: unit * 0.085, height: unit * 0.1), Paint()..color = Colors.white);
          canvas.drawOval(Rect.fromCenter(center: eye, width: unit * 0.065, height: unit * 0.08), Paint()..color = _outline);
          _star(canvas, eye + Offset(unit * 0.012, -unit * 0.015), unit * 0.02 * (0.7 + _wave(2).abs() * 0.5), Colors.white);
        }
    }
  }

  void _mouth(Canvas canvas, double unit, Offset center) {
    final ink = _ink(unit);
    final fill = Paint()..color = const Color(0xFF3A0B16);
    switch (look.mouth) {
      case LiveMouth.smile:
        canvas.drawArc(Rect.fromCenter(center: center - Offset(0, unit * 0.015), width: unit * 0.09, height: unit * 0.06), 0.2, math.pi - 0.4, false, ink);
      case LiveMouth.grin || LiveMouth.laugh || LiveMouth.tongue:
        final open = look.mouth == LiveMouth.laugh ? 0.08 + _wave(4).abs() * 0.03 : 0.07;
        final rect = Rect.fromCenter(center: center, width: unit * 0.13, height: unit * open);
        final path = Path()
          ..moveTo(rect.left, rect.top)
          ..lineTo(rect.right, rect.top)
          ..arcToPoint(Offset(rect.left, rect.top), radius: Radius.elliptical(rect.width / 2, rect.height));
        canvas.drawPath(path, fill);
        canvas.save();
        canvas.clipPath(path);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(center.dx, rect.top + rect.height * 1.05), width: rect.width * 0.6, height: rect.height * 0.9),
          Paint()..color = const Color(0xFFFF6B8A),
        );
        canvas.restore();
        canvas.drawPath(path, _ink(unit, 0.014));
        if (look.mouth == LiveMouth.tongue) {
          final tongue = Rect.fromCenter(
            center: Offset(center.dx + unit * 0.02, rect.bottom + unit * 0.015 + _wave(2) * unit * 0.005),
            width: unit * 0.05,
            height: unit * 0.06,
          );
          canvas
            ..drawOval(tongue, Paint()..color = const Color(0xFFFF6B8A))
            ..drawOval(tongue, _ink(unit, 0.012));
        }
      case LiveMouth.frown:
        canvas.drawArc(
          Rect.fromCenter(center: center + Offset(0, unit * 0.03), width: unit * 0.09, height: unit * 0.06),
          math.pi + 0.3,
          math.pi - 0.6,
          false,
          ink,
        );
      case LiveMouth.open:
        final grow = 1 + _wave(2).abs() * 0.2;
        final rect = Rect.fromCenter(center: center + Offset(0, unit * 0.01), width: unit * 0.06 * grow, height: unit * 0.08 * grow);
        canvas
          ..drawOval(rect, fill)
          ..drawOval(rect, _ink(unit, 0.014));
      case LiveMouth.flat:
        canvas.drawLine(center + Offset(-unit * 0.04, 0), center + Offset(unit * 0.04, 0), ink);
      case LiveMouth.smirk:
        final path = Path()
          ..moveTo(center.dx - unit * 0.045, center.dy + unit * 0.005)
          ..quadraticBezierTo(center.dx + unit * 0.01, center.dy + unit * 0.02, center.dx + unit * 0.05, center.dy - unit * 0.02);
        canvas.drawPath(path, ink);
      case LiveMouth.wobbly:
        final path = Path()..moveTo(center.dx - unit * 0.06, center.dy);
        for (var index = 0; index < 4; index++) {
          final x = center.dx - unit * 0.06 + unit * 0.03 * (index + 1);
          path.quadraticBezierTo(x - unit * 0.015, center.dy + (index.isEven ? -1 : 1) * unit * 0.02, x, center.dy);
        }
        canvas.drawPath(path, ink);
    }
  }

  void _effectBehind(Canvas canvas, double s) {
    switch (look.effect) {
      case LiveEffect.flames:
        for (var index = 0; index < 5; index++) {
          final x = s * (0.2 + index * 0.15);
          final flicker = _wave(3, index * 0.37);
          final height = s * (0.28 + 0.06 * flicker + (index == 2 ? 0.1 : 0));
          _flame(canvas, Offset(x, s * 0.8), s * 0.16, height);
        }
      case LiveEffect.sparkles:
        for (var index = 0; index < 5; index++) {
          final angle = index / 5 * 2 * math.pi + t * 0.6;
          final twinkle = (_wave(2, index * 0.2) + 1) / 2;
          _star(
            canvas,
            Offset(s * 0.5 + math.cos(angle) * s * 0.38, s * 0.42 + math.sin(angle) * s * 0.32),
            s * 0.035 * (0.4 + twinkle),
            const Color(0xFFFFE600),
          );
        }
      case LiveEffect.halo:
        final y = s * 0.1 + _wave(1) * s * 0.015;
        canvas.drawOval(
          Rect.fromCenter(center: Offset(s * 0.5, y), width: s * 0.3, height: s * 0.07),
          Paint()
            ..color = const Color(0xFFFFE600)
            ..style = PaintingStyle.stroke
            ..strokeWidth = s * 0.025
            ..maskFilter = MaskFilter.blur(BlurStyle.solid, s * 0.012),
        );
      case LiveEffect.rocket:
        for (var index = 0; index < 4; index++) {
          final p = (t * 2 + index / 4) % 1;
          canvas.drawCircle(
            Offset(s * (0.32 - p * 0.18), s * (0.6 + p * 0.25)),
            s * 0.05 * (1 - p),
            Paint()..color = Color.lerp(const Color(0xFFFFE600), const Color(0xFFFF5500), p)!.withValues(alpha: 1 - p),
          );
        }
      default:
    }
  }

  void _effectFront(Canvas canvas, double s) {
    switch (look.effect) {
      case LiveEffect.hearts || LiveEffect.hug:
        for (var index = 0; index < 4; index++) {
          final p = (t + index / 4) % 1;
          final x = s * (0.18 + index * 0.21) + math.sin(p * 2 * math.pi + index) * s * 0.03;
          _heart(canvas, Offset(x, s * (0.5 - p * 0.42)), s * (0.06 + 0.04 * (1 - p)), const Color(0xFFFF2A6D).withValues(alpha: 1 - p * 0.9));
        }
      case LiveEffect.joyTears:
        for (final side in [-1.0, 1.0]) {
          for (var index = 0; index < 2; index++) {
            final p = (t * 2 + index * 0.5) % 1;
            final origin = _faceCenter(s) + Offset(side * (_eyeGap(s) + s * 0.025), 0);
            final point = origin + Offset(side * p * s * 0.2, -math.sin(p * math.pi) * s * 0.1 + p * s * 0.05);
            _drop(canvas, point, s * 0.035, 1 - p);
          }
        }
      case LiveEffect.tears:
        for (final side in [-1.0, 1.0]) {
          final x = _faceCenter(s).dx + side * _eyeGap(s);
          canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTWH(x - s * 0.018, _faceCenter(s).dy + s * 0.04, s * 0.036, s * 0.22), Radius.circular(s * 0.02)),
            Paint()..color = const Color(0xFF4FC3F7).withValues(alpha: 0.8),
          );
          final p = (t * 2 + (side > 0 ? 0.5 : 0)) % 1;
          _drop(canvas, Offset(x, _faceCenter(s).dy + s * (0.08 + p * 0.25)), s * 0.03, 1 - p * 0.5);
        }
      case LiveEffect.steam:
        for (final side in [-1.0, 1.0]) {
          for (var index = 0; index < 3; index++) {
            final p = (t * 1.5 + index / 3) % 1;
            canvas.drawCircle(
              Offset(s * (0.5 + side * (0.2 + p * 0.12)), s * (0.16 - p * 0.12)),
              s * (0.03 + p * 0.05),
              Paint()..color = Colors.white.withValues(alpha: 0.85 * (1 - p)),
            );
          }
        }
      case LiveEffect.confetti:
        for (var index = 0; index < 14; index++) {
          final p = (t + index * 0.071) % 1;
          final x = s * ((index * 0.137) % 1) + math.sin((p + index) * 2 * math.pi) * s * 0.03;
          canvas.save();
          canvas.translate(x, s * (p * 0.95));
          canvas.rotate(p * 6 + index);
          canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: s * 0.035, height: s * 0.018), Paint()..color = _confetti[index % _confetti.length]);
          canvas.restore();
        }
      case LiveEffect.snooze:
        for (var index = 0; index < 3; index++) {
          final p = (t + index / 3) % 1;
          _text(
            canvas,
            'Z',
            Offset(s * (0.66 + p * 0.2), s * (0.3 - p * 0.24)),
            s * (0.07 + p * 0.06),
            Colors.white.withValues(alpha: 1 - p),
            weight: FontWeight.w900,
            stroke: true,
          );
        }
      case LiveEffect.question:
        for (var index = 0; index < 2; index++) {
          final bob = _wave(1, index * 0.5) * s * 0.02;
          _text(
            canvas,
            '?',
            Offset(s * (0.78 + index * 0.08), s * (0.14 + index * 0.08) + bob),
            s * (0.14 - index * 0.04),
            const Color(0xFFFFE600),
            weight: FontWeight.w900,
            stroke: true,
          );
        }
      case LiveEffect.alarm:
        final shake = _wave(6) * s * 0.01;
        _text(canvas, '!!', Offset(s * 0.82 + shake, s * 0.14), s * 0.15, const Color(0xFFFF2A2A), weight: FontWeight.w900, stroke: true);
        for (var index = 0; index < 3; index++) {
          final angle = -math.pi / 2 + (index - 1) * 0.5;
          final start = Offset(s * 0.5 + math.cos(angle) * s * 0.33, s * 0.4 + math.sin(angle) * s * 0.33);
          final end = Offset(s * 0.5 + math.cos(angle) * s * 0.42, s * 0.4 + math.sin(angle) * s * 0.42);
          canvas.drawLine(start, end, _ink(s, 0.022)..color = Colors.white);
        }
      case LiveEffect.coffee:
        final mug = Rect.fromLTWH(s * 0.62, s * 0.5, s * 0.17, s * 0.17);
        for (var index = 0; index < 3; index++) {
          final x = mug.left + mug.width * (0.25 + index * 0.25);
          final path = Path()..moveTo(x, mug.top - s * 0.02);
          for (var step = 1; step <= 4; step++) {
            path.lineTo(x + math.sin((t * 2 + step * 0.3 + index) * 2 * math.pi) * s * 0.012, mug.top - s * 0.02 - step * s * 0.03);
          }
          canvas.drawPath(
            path,
            Paint()
              ..color = Colors.white.withValues(alpha: 0.75)
              ..style = PaintingStyle.stroke
              ..strokeWidth = s * 0.012
              ..strokeCap = StrokeCap.round,
          );
        }
        final body = RRect.fromRectAndCorners(mug, bottomLeft: Radius.circular(s * 0.04), bottomRight: Radius.circular(s * 0.04));
        canvas
          ..drawArc(
            Rect.fromCenter(center: Offset(mug.right, mug.center.dy), width: s * 0.08, height: s * 0.08),
            -math.pi / 2,
            math.pi,
            false,
            _ink(s, 0.03)..color = Colors.white,
          )
          ..drawRRect(body.inflate(s * 0.012), Paint()..color = Colors.white)
          ..drawRRect(body, Paint()..color = const Color(0xFFFF7043))
          ..drawRect(Rect.fromLTWH(mug.left, mug.top, mug.width, s * 0.03), Paint()..color = const Color(0xFF5D3A1A));
      case LiveEffect.coins:
        for (var index = 0; index < 6; index++) {
          final p = (t + index / 6) % 1;
          final center = Offset(s * (0.12 + (index * 0.29) % 0.8), s * (p * 0.85));
          final squash = math.cos((p * 3 + index) * 2 * math.pi).abs();
          final rect = Rect.fromCenter(center: center, width: s * 0.08 * (0.2 + squash * 0.8), height: s * 0.08);
          canvas
            ..drawOval(rect, Paint()..color = const Color(0xFFFFC107))
            ..drawOval(rect, _ink(s, 0.008)..color = const Color(0xFFB8860B));
        }
      case LiveEffect.thumbs:
        final bounce = _wave(2).abs() * s * 0.04;
        _emoji(canvas, '👍', Offset(s * 0.8, s * 0.5 - bounce), s * 0.2);
      case LiveEffect.muscles:
        final flex = 1 + _wave(2).abs() * 0.15;
        _emoji(canvas, '💪', Offset(s * 0.17, s * 0.42), s * 0.16 * flex);
        _emoji(canvas, '💪', Offset(s * 0.83, s * 0.42), s * 0.16 * flex);
      case LiveEffect.rocket:
        _emoji(canvas, '🚀', Offset(s * 0.78, s * 0.2 + _wave(2) * s * 0.02), s * 0.18);
      default:
    }
  }

  static const _captionGradient = [Color(0xFF00E5FF), Color(0xFF3D8BFF), Color(0xFFB45CFF), Color(0xFFFF4FA3)];

  void _caption(Canvas canvas, double s) {
    final maxWidth = s * 0.96;
    var fontSize = s * 0.16;
    TextPainter layer(Paint foreground) => TextPainter(
      text: TextSpan(
        text: caption,
        style: _font.copyWith(fontSize: fontSize, fontWeight: FontWeight.w900, height: 1, letterSpacing: fontSize * 0.02, foreground: foreground),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      maxLines: 2,
    )..layout(maxWidth: maxWidth);
    Paint ring(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = fontSize * width
      ..strokeJoin = StrokeJoin.round;
    var probe = layer(Paint());
    for (var attempt = 0; attempt < 8 && (probe.didExceedMaxLines || probe.height > s * 0.25); attempt++) {
      fontSize *= 0.88;
      probe = layer(Paint());
    }
    final bounds = Rect.fromLTWH(0, 0, probe.width, probe.height);
    final solid = look.captionColor;
    final fill = Paint();
    if (solid != null) {
      fill.color = solid;
    } else {
      fill.shader = LinearGradient(colors: _captionGradient).createShader(bounds);
    }
    final pop = 1 + math.pow(_wave(1).abs(), 8).toDouble() * 0.06;
    final anchor = Offset(s * 0.5, s * 0.86);
    canvas.save();
    canvas.translate(anchor.dx, anchor.dy);
    canvas.rotate(-0.05);
    canvas.scale(pop);
    final origin = Offset(-probe.width / 2, -probe.height / 2);
    layer(ring(_outline, 0.5)).paint(canvas, origin);
    layer(ring(Colors.white, 0.32)).paint(canvas, origin);
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    layer(fill).paint(canvas, Offset.zero);
    canvas.restore();
    canvas.restore();
  }

  void _text(Canvas canvas, String text, Offset center, double size, Color color, {FontWeight weight = FontWeight.bold, bool stroke = false}) {
    TextPainter build(Paint? foreground) => TextPainter(
      text: TextSpan(
        text: text,
        style: _font.copyWith(fontSize: size, fontWeight: weight, height: 1, color: foreground == null ? color : null, foreground: foreground),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final fill = build(null);
    final origin = center - Offset(fill.width / 2, fill.height / 2);
    if (stroke) {
      build(
        Paint()
          ..color = _outline.withValues(alpha: color.a)
          ..style = PaintingStyle.stroke
          ..strokeWidth = size * 0.2
          ..strokeJoin = StrokeJoin.round,
      ).paint(canvas, origin);
    }
    fill.paint(canvas, origin);
  }

  void _heart(Canvas canvas, Offset center, double size, Color color) {
    final w = size;
    final path = Path()
      ..moveTo(center.dx, center.dy + w * 0.35)
      ..cubicTo(center.dx - w * 0.9, center.dy - w * 0.2, center.dx - w * 0.35, center.dy - w * 0.75, center.dx, center.dy - w * 0.25)
      ..cubicTo(center.dx + w * 0.35, center.dy - w * 0.75, center.dx + w * 0.9, center.dy - w * 0.2, center.dx, center.dy + w * 0.35)
      ..close();
    canvas
      ..drawPath(
        path,
        Paint()
          ..color = Colors.white.withValues(alpha: color.a)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.18,
      )
      ..drawPath(path, Paint()..color = color);
  }

  void _drop(Canvas canvas, Offset center, double size, double opacity) {
    final path = Path()
      ..moveTo(center.dx, center.dy - size)
      ..quadraticBezierTo(center.dx + size * 0.8, center.dy + size * 0.1, center.dx, center.dy + size * 0.6)
      ..quadraticBezierTo(center.dx - size * 0.8, center.dy + size * 0.1, center.dx, center.dy - size)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFF4FC3F7).withValues(alpha: opacity.clamp(0, 1)));
  }

  void _star(Canvas canvas, Offset center, double radius, Color color) {
    final path = Path();
    for (var index = 0; index < 8; index++) {
      final angle = index * math.pi / 4 - math.pi / 2;
      final r = index.isEven ? radius : radius * 0.35;
      final point = center + Offset(math.cos(angle) * r, math.sin(angle) * r);
      index == 0 ? path.moveTo(point.dx, point.dy) : path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  void _flame(Canvas canvas, Offset base, double width, double height) {
    Path tongue(double scale) => Path()
      ..moveTo(base.dx - width * 0.5 * scale, base.dy)
      ..quadraticBezierTo(base.dx - width * 0.6 * scale, base.dy - height * 0.5 * scale, base.dx, base.dy - height * scale)
      ..quadraticBezierTo(base.dx + width * 0.6 * scale, base.dy - height * 0.5 * scale, base.dx + width * 0.5 * scale, base.dy)
      ..close();
    canvas
      ..drawPath(tongue(1), Paint()..color = const Color(0xFFFF5500))
      ..drawPath(tongue(0.6), Paint()..color = const Color(0xFFFFC400));
  }

  @override
  bool shouldRepaint(covariant _LivePainter oldDelegate) => oldDelegate.look != look || oldDelegate.caption != caption || oldDelegate._font != _font;
}
