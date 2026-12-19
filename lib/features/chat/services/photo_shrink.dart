import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../../../core/image/browser_photo.dart';
import '../../../core/image/native_jpeg.dart';

enum MediaQuality {
  compact,
  original;

  static MediaQuality fromString(String? value) => values.firstWhere((quality) => quality.name == value, orElse: () => MediaQuality.compact);
}

class ShrunkPhoto {
  const ShrunkPhoto({required this.bytes, required this.mime, required this.width, required this.height, required this.preview});

  final Uint8List bytes;
  final String mime;
  final int width;
  final int height;
  final String preview;
}

class PhotoShrink {
  PhotoShrink._();

  static const compactSide = 1600;
  static const compactQuality = 80;
  static const originalQuality = 95;
  static const previewSide = 64;
  static const previewQuality = 70;

  static Future<ShrunkPhoto?> shrink(Uint8List bytes, {MediaQuality quality = MediaQuality.compact}) async {
    if (kIsWeb) return _shrinkInBrowser(bytes, quality);
    final ui.ImageDescriptor descriptor;
    try {
      descriptor = await ui.ImageDescriptor.encoded(await ui.ImmutableBuffer.fromUint8List(bytes));
    } on Object {
      return null;
    }
    try {
      final width = descriptor.width;
      final height = descriptor.height;
      if (width <= 0 || height <= 0) return null;
      final preview = await _preview(descriptor, width, height);
      if (quality == MediaQuality.original && isJpeg(bytes)) {
        final clean = stripJpegMetadata(bytes);
        if (clean != null) return ShrunkPhoto(bytes: clean, mime: 'image/jpeg', width: width, height: height, preview: preview);
      }
      final (targetWidth, targetHeight) = quality == MediaQuality.compact ? fit(width, height, compactSide) : (width, height);
      final pixels = await _decode(descriptor, targetWidth, targetHeight);
      if (pixels == null) return null;
      final level = quality == MediaQuality.compact ? compactQuality : originalQuality;
      if (isJpeg(bytes) || !await compute(_transparent, pixels.$1)) {
        final native = await const NativeJpeg().encode(pixels.$1, pixels.$2, pixels.$3, level);
        if (native != null && isJpeg(native)) {
          return ShrunkPhoto(bytes: native, mime: 'image/jpeg', width: pixels.$2, height: pixels.$3, preview: preview);
        }
      }
      final (encoded, mime) = await compute(_encode, (pixels.$1, pixels.$2, pixels.$3, level));
      return ShrunkPhoto(bytes: encoded, mime: mime, width: pixels.$2, height: pixels.$3, preview: preview);
    } on Object {
      return null;
    } finally {
      descriptor.dispose();
    }
  }

  static Future<ShrunkPhoto?> _shrinkInBrowser(Uint8List bytes, MediaQuality quality) async {
    final kept = quality == MediaQuality.original ? stripJpegMetadata(bytes) : null;
    final result = await browserShrink(
      bytes,
      target: kept != null ? null : (width, height) => quality == MediaQuality.compact ? fit(width, height, compactSide) : (width, height),
      previewTarget: (width, height) => fit(width, height, previewSide),
      quality: quality == MediaQuality.compact ? compactQuality : originalQuality,
      previewQuality: previewQuality,
      opaque: isJpeg(bytes),
    );
    if (result == null) return null;
    if (kept != null) return ShrunkPhoto(bytes: kept, mime: 'image/jpeg', width: result.width, height: result.height, preview: result.preview);
    final encoded = result.bytes;
    if (encoded == null) return null;
    return ShrunkPhoto(bytes: encoded, mime: result.mime, width: result.encodedWidth, height: result.encodedHeight, preview: result.preview);
  }

  static (int, int) fit(int width, int height, int side) {
    final longest = width > height ? width : height;
    if (longest <= side) return (width, height);
    return width >= height ? (side, (height * side / width).round().clamp(1, side)) : ((width * side / height).round().clamp(1, side), side);
  }

  static Future<(Uint8List, int, int)?> _decode(ui.ImageDescriptor descriptor, int width, int height) async {
    final codec = await descriptor.instantiateCodec(targetWidth: width, targetHeight: height);
    try {
      final frame = await codec.getNextFrame();
      final image = frame.image;
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        if (data == null) return null;
        return (data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), image.width, image.height);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  static Future<String> _preview(ui.ImageDescriptor descriptor, int width, int height) async {
    final (targetWidth, targetHeight) = fit(width, height, previewSide);
    final pixels = await _decode(descriptor, targetWidth, targetHeight);
    if (pixels == null) return '';
    return base64Encode(img.encodeJpg(_image(pixels.$1, pixels.$2, pixels.$3, flatten: true), quality: previewQuality));
  }

  static img.Image _image(Uint8List rgba, int width, int height, {bool flatten = false}) {
    final image = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      bytesOffset: rgba.offsetInBytes,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    if (!flatten) return image;
    return img.Image.fromBytes(width: width, height: height, bytes: _flatten(rgba).buffer, numChannels: 3, order: img.ChannelOrder.rgb);
  }

  static Uint8List _flatten(Uint8List rgba) {
    final rgb = Uint8List(rgba.length ~/ 4 * 3);
    for (var source = 0, target = 0; source < rgba.length; source += 4, target += 3) {
      final alpha = rgba[source + 3];
      rgb[target] = (rgba[source] * alpha + 255 * (255 - alpha)) ~/ 255;
      rgb[target + 1] = (rgba[source + 1] * alpha + 255 * (255 - alpha)) ~/ 255;
      rgb[target + 2] = (rgba[source + 2] * alpha + 255 * (255 - alpha)) ~/ 255;
    }
    return rgb;
  }

  static bool _transparent(Uint8List rgba) {
    for (var index = 3; index < rgba.length; index += 4) {
      if (rgba[index] != 255) return true;
    }
    return false;
  }

  static (Uint8List, String) _encode((Uint8List, int, int, int) input) {
    final (rgba, width, height, quality) = input;
    if (_transparent(rgba)) return (img.encodePng(_image(rgba, width, height), level: 6), 'image/png');
    return (img.encodeJpg(_image(rgba, width, height, flatten: true), quality: quality), 'image/jpeg');
  }

  static bool isJpeg(Uint8List bytes) => bytes.length > 4 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;

  static const _keptMarkers = {0xE0, 0xE2, 0xEE};

  static Uint8List? stripJpegMetadata(Uint8List bytes) {
    if (!isJpeg(bytes)) return null;
    final output = BytesBuilder(copy: false)..add(const [0xFF, 0xD8]);
    var orientation = 1;
    var offset = 2;
    var oriented = false;
    while (offset + 4 <= bytes.length) {
      if (bytes[offset] != 0xFF) return null;
      final marker = bytes[offset + 1];
      if (marker == 0xFF) {
        offset++;
        continue;
      }
      if (marker == 0xD9) return null;
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
        output.add(Uint8List.sublistView(bytes, offset, offset + 2));
        offset += 2;
        continue;
      }
      final length = bytes[offset + 2] << 8 | bytes[offset + 3];
      final end = offset + 2 + length;
      if (length < 2 || end > bytes.length) return null;
      if (marker == 0xDA) {
        if (!oriented && orientation != 1) output.add(_orientationSegment(orientation));
        output.add(Uint8List.sublistView(bytes, offset));
        return output.takeBytes();
      }
      final application = marker >= 0xE0 && marker <= 0xEF;
      if (marker == 0xE1) orientation = _orientation(Uint8List.sublistView(bytes, offset + 4, end)) ?? orientation;
      if (!application && marker != 0xFE) {
        if (!oriented && orientation != 1) {
          output.add(_orientationSegment(orientation));
          oriented = true;
        }
        output.add(Uint8List.sublistView(bytes, offset, end));
      } else if (_keptMarkers.contains(marker)) {
        output.add(Uint8List.sublistView(bytes, offset, end));
      }
      offset = end;
    }
    return null;
  }

  static int? _orientation(Uint8List segment) {
    if (segment.length < 14 || ascii.decode(segment.sublist(0, 4), allowInvalid: true) != 'Exif') return null;
    final tiff = Uint8List.sublistView(segment, 6);
    final little = tiff[0] == 0x49 && tiff[1] == 0x49;
    if (!little && !(tiff[0] == 0x4D && tiff[1] == 0x4D)) return null;
    final data = ByteData.sublistView(tiff);
    final endian = little ? Endian.little : Endian.big;
    final first = data.getUint32(4, endian);
    if (first + 2 > tiff.length) return null;
    final count = data.getUint16(first, endian);
    for (var index = 0; index < count; index++) {
      final entry = first + 2 + index * 12;
      if (entry + 12 > tiff.length) return null;
      if (data.getUint16(entry, endian) == 0x0112) {
        final value = data.getUint16(entry + 8, endian);
        return value >= 1 && value <= 8 ? value : null;
      }
    }
    return null;
  }

  static Uint8List _orientationSegment(int orientation) {
    final tiff = BytesBuilder()
      ..add(const [0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, 0x00, 0x01, 0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01])
      ..add([0x00, orientation, 0x00, 0x00])
      ..add(const [0x00, 0x00, 0x00, 0x00]);
    final payload = [...ascii.encode('Exif'), 0, 0, ...tiff.takeBytes()];
    final length = payload.length + 2;
    return Uint8List.fromList([0xFF, 0xE1, length >> 8, length & 0xFF, ...payload]);
  }
}
