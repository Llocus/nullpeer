import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import 'image_depth.dart';

class StickerImageProcessor {
  static double _colorDistance(num r1, num g1, num b1, num r2, num g2, num b2) {
    final dr = r1 - r2;
    final dg = g1 - g2;
    final db = b1 - b2;
    return sqrt(dr * dr + dg * dg + db * db) / 441.67295593;
  }

  static img.Image ensureRgba(img.Image input) {
    if (input.numChannels == 4 && input.hasAlpha) return ImageDepth.narrow(input);
    final rgba = img.Image(width: input.width, height: input.height, numChannels: 4);
    for (var y = 0; y < input.height; y++) {
      for (var x = 0; x < input.width; x++) {
        final p = input.getPixel(x, y);
        rgba.setPixelRgba(x, y, p.r, p.g, p.b, p.a);
      }
    }
    return rgba;
  }

  static img.Image removeBackgroundAuto(img.Image input, {double tolerance = 0.22}) {
    final imageRgba = ensureRgba(input);
    final w = imageRgba.width;
    final h = imageRgba.height;
    final result = img.Image.from(imageRgba);
    final visited = Uint8List(w * h);

    final seedColors = <List<num>>[];
    final step = max(1, min(w, h) ~/ 40);

    for (var x = 0; x < w; x += step) {
      final pTop = imageRgba.getPixel(x, 0);
      seedColors.add([pTop.r, pTop.g, pTop.b]);
      final pBot = imageRgba.getPixel(x, h - 1);
      seedColors.add([pBot.r, pBot.g, pBot.b]);
    }
    for (var y = 0; y < h; y += step) {
      final pLeft = imageRgba.getPixel(0, y);
      seedColors.add([pLeft.r, pLeft.g, pLeft.b]);
      final pRight = imageRgba.getPixel(w - 1, y);
      seedColors.add([pRight.r, pRight.g, pRight.b]);
    }

    bool matchesSeeds(num r, num g, num b) {
      for (final s in seedColors) {
        if (_colorDistance(r, g, b, s[0], s[1], s[2]) <= tolerance) {
          return true;
        }
      }
      return false;
    }

    final queue = <int>[];

    void enqueueIfMatch(int x, int y) {
      final idx = y * w + x;
      if (visited[idx] == 1) return;
      final p = imageRgba.getPixel(x, y);
      if (p.a == 0 || matchesSeeds(p.r, p.g, p.b)) {
        visited[idx] = 1;
        result.setPixelRgba(x, y, p.r, p.g, p.b, 0);
        queue.add(idx);
      }
    }

    for (var x = 0; x < w; x++) {
      enqueueIfMatch(x, 0);
      enqueueIfMatch(x, h - 1);
    }
    for (var y = 0; y < h; y++) {
      enqueueIfMatch(0, y);
      enqueueIfMatch(w - 1, y);
    }

    var head = 0;
    while (head < queue.length) {
      final cur = queue[head++];
      final cx = cur % w;
      final cy = cur ~/ w;
      final cp = imageRgba.getPixel(cx, cy);

      const dx = [0, 0, 1, -1];
      const dy = [1, -1, 0, 0];

      for (var i = 0; i < 4; i++) {
        final nx = cx + dx[i];
        final ny = cy + dy[i];

        if (nx >= 0 && nx < w && ny >= 0 && ny < h) {
          final nIdx = ny * w + nx;
          if (visited[nIdx] == 0) {
            final np = imageRgba.getPixel(nx, ny);
            if (np.a == 0) {
              visited[nIdx] = 1;
              result.setPixelRgba(nx, ny, np.r, np.g, np.b, 0);
              queue.add(nIdx);
            } else {
              final distSeed = matchesSeeds(np.r, np.g, np.b);
              final distParent = _colorDistance(cp.r, cp.g, cp.b, np.r, np.g, np.b) <= (tolerance * 0.75);
              if (distSeed || distParent) {
                visited[nIdx] = 1;
                result.setPixelRgba(nx, ny, np.r, np.g, np.b, 0);
                queue.add(nIdx);
              }
            }
          }
        }
      }
    }

    return result;
  }

  static img.Image magicWand(img.Image input, int startX, int startY, {double tolerance = 0.18}) {
    final imageRgba = ensureRgba(input);
    final w = imageRgba.width;
    final h = imageRgba.height;
    if (startX < 0 || startX >= w || startY < 0 || startY >= h) return imageRgba;

    final targetPixel = imageRgba.getPixel(startX, startY);
    if (targetPixel.a == 0) return imageRgba;

    final tr = targetPixel.r;
    final tg = targetPixel.g;
    final tb = targetPixel.b;

    final result = img.Image.from(imageRgba);
    final visited = Uint8List(w * h);
    final queue = <int>[startY * w + startX];
    visited[startY * w + startX] = 1;
    result.setPixelRgba(startX, startY, tr, tg, tb, 0);

    var head = 0;
    while (head < queue.length) {
      final cur = queue[head++];
      final cx = cur % w;
      final cy = cur ~/ w;

      const dx = [0, 0, 1, -1];
      const dy = [1, -1, 0, 0];

      for (var i = 0; i < 4; i++) {
        final nx = cx + dx[i];
        final ny = cy + dy[i];

        if (nx >= 0 && nx < w && ny >= 0 && ny < h) {
          final nIdx = ny * w + nx;
          if (visited[nIdx] == 0) {
            final np = imageRgba.getPixel(nx, ny);
            if (np.a > 0 && _colorDistance(tr, tg, tb, np.r, np.g, np.b) <= tolerance) {
              visited[nIdx] = 1;
              result.setPixelRgba(nx, ny, np.r, np.g, np.b, 0);
              queue.add(nIdx);
            }
          }
        }
      }
    }
    return result;
  }

  static img.Image applyBrush(img.Image current, img.Image original, List<Offset> points, double radius, bool isErase) {
    final currentRgba = ensureRgba(current);
    final originalRgba = ensureRgba(original);
    final w = currentRgba.width;
    final h = currentRgba.height;
    final result = img.Image.from(currentRgba);
    final rInt = radius.ceil();
    final r2 = radius * radius;

    for (final pt in points) {
      final cx = pt.dx.round();
      final cy = pt.dy.round();

      for (var dy = -rInt; dy <= rInt; dy++) {
        final py = cy + dy;
        if (py < 0 || py >= h) continue;
        for (var dx = -rInt; dx <= rInt; dx++) {
          final px = cx + dx;
          if (px < 0 || px >= w) continue;
          if (dx * dx + dy * dy <= r2) {
            if (isErase) {
              result.setPixelRgba(px, py, 0, 0, 0, 0);
            } else {
              final origPixel = originalRgba.getPixel(px, py);
              result.setPixelRgba(px, py, origPixel.r, origPixel.g, origPixel.b, origPixel.a);
            }
          }
        }
      }
    }
    return result;
  }

  static img.Image addWhiteOutline(img.Image input, {int outlineWidth = 6, Color outlineColor = Colors.white}) {
    final imageRgba = ensureRgba(input);
    final w = imageRgba.width;
    final h = imageRgba.height;
    final result = img.Image(width: w, height: h, numChannels: 4);

    final mask = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (imageRgba.getPixel(x, y).a > 40) {
          mask[y * w + x] = 1;
        }
      }
    }

    final boundaryPoints = <int>[];
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (mask[y * w + x] == 1) {
          if (x == 0 ||
              x == w - 1 ||
              y == 0 ||
              y == h - 1 ||
              mask[y * w + (x - 1)] == 0 ||
              mask[y * w + (x + 1)] == 0 ||
              mask[(y - 1) * w + x] == 0 ||
              mask[(y + 1) * w + x] == 0) {
            boundaryPoints.add(y * w + x);
          }
        }
      }
    }

    final outlineMask = Uint8List(w * h);
    final r2 = outlineWidth * outlineWidth;

    for (final p in boundaryPoints) {
      final bx = p % w;
      final by = p ~/ w;

      for (var dy = -outlineWidth; dy <= outlineWidth; dy++) {
        final ny = by + dy;
        if (ny < 0 || ny >= h) continue;
        for (var dx = -outlineWidth; dx <= outlineWidth; dx++) {
          final nx = bx + dx;
          if (nx < 0 || nx >= w) continue;
          if (dx * dx + dy * dy <= r2) {
            outlineMask[ny * w + nx] = 1;
          }
        }
      }
    }

    final red = (outlineColor.r * 255.0).round().clamp(0, 255);
    final green = (outlineColor.g * 255.0).round().clamp(0, 255);
    final blue = (outlineColor.b * 255.0).round().clamp(0, 255);
    final alpha = (outlineColor.a * 255.0).round().clamp(0, 255);

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final orig = imageRgba.getPixel(x, y);
        if (orig.a > 40) {
          result.setPixelRgba(x, y, orig.r, orig.g, orig.b, orig.a);
        } else if (outlineMask[y * w + x] == 1) {
          result.setPixelRgba(x, y, red, green, blue, alpha);
        } else {
          result.setPixelRgba(x, y, 0, 0, 0, 0);
        }
      }
    }

    return result;
  }

  static img.Image cropImage(img.Image input, int x, int y, int width, int height) {
    final cx = max(0, min(x, input.width - 1));
    final cy = max(0, min(y, input.height - 1));
    final cw = max(1, min(width, input.width - cx));
    final ch = max(1, min(height, input.height - cy));
    return img.copyCrop(input, x: cx, y: cy, width: cw, height: ch);
  }

  static img.Image resizeToStickerDimensions(img.Image input, {int maxDim = 512}) {
    if (input.width <= maxDim && input.height <= maxDim) return input;
    if (input.width >= input.height) {
      return img.copyResize(input, width: maxDim, interpolation: img.Interpolation.cubic);
    } else {
      return img.copyResize(input, height: maxDim, interpolation: img.Interpolation.cubic);
    }
  }

  static Future<Uint8List> renderFinalStickerWithText({
    required img.Image processedImage,
    bool withOutline = false,
    int outlineWidth = 6,
    Color outlineColor = Colors.white,
    String? memeText,
    Color textColor = const Color(0xFFFFEB3B),
    Offset? textNormalizedPos,
    double fontSize = 28,
  }) async {
    var readyImage = processedImage;
    if (withOutline) {
      readyImage = addWhiteOutline(readyImage, outlineWidth: outlineWidth, outlineColor: outlineColor);
    }

    readyImage = resizeToStickerDimensions(readyImage, maxDim: 512);
    final pngBytes = Uint8List.fromList(img.encodePng(readyImage));

    if (memeText == null || memeText.trim().isEmpty) {
      return pngBytes;
    }

    final codec = await ui.instantiateImageCodec(pngBytes);
    final frame = await codec.getNextFrame();
    final uiImg = frame.image;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, uiImg.width.toDouble(), uiImg.height.toDouble()));

    canvas.drawImage(uiImg, Offset.zero, Paint());

    final pos = textNormalizedPos ?? const Offset(0.5, 0.85);
    final textSpan = TextSpan(
      text: memeText.trim(),
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        color: textColor,
        shadows: const [
          Shadow(offset: Offset(-2, -2), color: Colors.black),
          Shadow(offset: Offset(2, -2), color: Colors.black),
          Shadow(offset: Offset(2, 2), color: Colors.black),
          Shadow(offset: Offset(-2, 2), color: Colors.black),
          Shadow(offset: Offset(0, 3), blurRadius: 4, color: Colors.black54),
        ],
      ),
    );

    final textPainter = TextPainter(text: textSpan, textDirection: TextDirection.ltr, textAlign: TextAlign.center)..layout(maxWidth: uiImg.width * 0.9);

    final tx = (uiImg.width * pos.dx - textPainter.width / 2).clamp(4.0, max(4.0, uiImg.width - textPainter.width - 4.0));
    final ty = (uiImg.height * pos.dy - textPainter.height / 2).clamp(4.0, max(4.0, uiImg.height - textPainter.height - 4.0));

    textPainter.paint(canvas, Offset(tx.toDouble(), ty.toDouble()));

    final picture = recorder.endRecording();
    final finalImage = await picture.toImage(uiImg.width, uiImg.height);
    final byteData = await finalImage.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }
}
