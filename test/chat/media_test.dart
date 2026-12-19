import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/services/photo_shrink.dart';
import 'package:nullpeer/features/chat/services/media_service.dart';
import 'package:nullpeer/features/chat/services/voice_recorder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List box(String type, List<int> body) {
  final size = 8 + body.length;
  return Uint8List.fromList([size >> 24 & 255, size >> 16 & 255, size >> 8 & 255, size & 255, ...latin1.encode(type), ...body]);
}

Uint8List phoneVideo(int mediaLength) {
  final stamps = [0, 0, 0, 0, 0xE1, 0x2A, 0x51, 0x10, 0xE1, 0x2A, 0x51, 0x20];
  return Uint8List.fromList([
    ...box('ftyp', ascii.encode('isom0000')),
    ...box('moov', [
      ...box('mvhd', [...stamps, ...List.filled(88, 1)]),
      ...box('udta', box('\xa9xyz', [0, 14, 0, 0, ...ascii.encode('+12.3456-045.6789/')])),
      ...box('trak', [
        ...box('tkhd', [...stamps, ...List.filled(72, 2)]),
        ...box('meta', ascii.encode('com.android.model Pixel 9')),
      ]),
    ]),
    ...box('mdat', List.generate(mediaLength, (index) => index % 251)),
  ]);
}

bool hasText(Uint8List data, String text) => latin1.decode(data).contains(text);

void main() {
  test('videos keep their frames but lose location, phone model and dates', () async {
    final original = phoneVideo(4000);
    final prepared = await PreparedFile.prepare(original, 'VID_20261209_143022.mp4');
    final sent = prepared.bytes;
    expect(prepared.name, 'video.mp4');
    expect(sent.length, original.length);
    expect(hasText(original, '+12.3456'), isTrue);
    expect(hasText(sent, '+12.3456'), isFalse);
    expect(hasText(sent, 'Pixel'), isFalse);
    expect(hasText(sent, 'udta'), isFalse);
    expect(hasText(sent, '\u00E1\u002A'), isFalse);
    expect(sent.sublist(sent.length - 4000), original.sublist(original.length - 4000));
    expect(hasText(sent, 'mvhd') && hasText(sent, 'tkhd') && hasText(sent, 'mdat'), isTrue);
  });

  test('large videos streamed from disk are scrubbed as they are read', () async {
    final directory = await Directory.systemTemp.createTemp('video-metadata');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/PXL_20261209.mp4');
    final original = phoneVideo(Attachment.streamThreshold + 1000);
    await file.writeAsBytes(original);
    final prepared = await PreparedFile.preparePath(file.path, 'PXL_20261209.mp4');
    expect(prepared.bytes, isEmpty);
    expect(prepared.name, 'video.mp4');
    final head = await prepared.readSegment(0, 400);
    expect(hasText(head, '+12.3456'), isFalse);
    expect(hasText(head, 'Pixel'), isFalse);
    final middle = await prepared.readSegment(150, 100);
    expect(middle, isNot(original.sublist(150, 250)));
    final tail = await prepared.readSegment(original.length - 500, 500);
    expect(tail, original.sublist(original.length - 500));
    expect(await file.readAsBytes(), original);
  });

  test('photos are re-encoded without metadata and get a preview', () async {
    final source = img.Image(width: 3000, height: 1500);
    img.fill(source, color: img.ColorRgb8(200, 30, 30));
    source.exif.imageIfd['Make'] = 'Spy camera';
    final prepared = await PreparedFile.prepare(img.encodeJpg(source), 'holiday.jpeg', asImage: true);
    expect(prepared.kind, AttachmentKind.image);
    expect(prepared.width, PhotoShrink.compactSide);
    expect(prepared.height, 800);
    expect(prepared.name, 'photo.jpg');
    expect(latin1.decode(prepared.bytes, allowInvalid: true), isNot(contains('Spy camera')));
    expect(prepared.preview, isNotEmpty);
  });

  test('HD photos keep every pixel and still lose their metadata', () async {
    final source = img.Image(width: 3000, height: 1500);
    img.fill(source, color: img.ColorRgb8(30, 200, 30));
    source.exif.imageIfd['Make'] = 'Spy camera';
    final original = img.encodeJpg(source);
    final prepared = await PreparedFile.prepare(original, 'holiday.jpeg', asImage: true, quality: MediaQuality.original);
    expect((prepared.width, prepared.height), (3000, 1500));
    expect(prepared.mime, 'image/jpeg');
    expect(latin1.decode(prepared.bytes, allowInvalid: true), isNot(contains('Spy camera')));
    expect(prepared.bytes.length, lessThan(original.length));
    expect(img.decodeJpg(prepared.bytes)!.getPixel(10, 10), img.decodeJpg(original)!.getPixel(10, 10));
    expect(prepared.preview, isNotEmpty);
  });

  test('stripping metadata keeps the photo upright', () {
    final source = img.encodeJpg(img.Image(width: 40, height: 20));
    final exif = img.ExifData()..imageIfd['Orientation'] = 6;
    exif.imageIfd['Make'] = 'Spy camera';
    final tagged = img.injectJpgExif(source, exif)!;
    final clean = PhotoShrink.stripJpegMetadata(tagged)!;
    expect(latin1.decode(clean, allowInvalid: true), isNot(contains('Spy camera')));
    expect(img.decodeJpgExif(clean)!.imageIfd.orientation, 6);
    expect(PhotoShrink.stripJpegMetadata(Uint8List.fromList([1, 2, 3])), isNull);
    expect(PhotoShrink.fit(4000, 3000, 1600), (1600, 1200));
    expect(PhotoShrink.fit(3000, 4000, 1600), (1200, 1600));
    expect(PhotoShrink.fit(800, 600, 1600), (800, 600));
  });

  test('attachment json is validated', () {
    final valid = {
      'blob': 'a' * 32,
      'key': base64Encode(List.filled(32, 1)),
      'digest': 'b' * 64,
      'name': 'C:\\Users\\x\\photo.png',
      'mime': 'image/png',
      'size': 10,
      'kind': 'image',
    };
    final parsed = Attachment.fromJson(valid)!;
    expect(parsed.name, 'photo.png');
    expect(Attachment.fromJson(parsed.toJson()), parsed);
    expect(Attachment.fromJson({...valid, 'blob': '../x'}), isNull);
    expect(Attachment.fromJson({...valid, 'key': base64Encode(List.filled(16, 1))}), isNull);
    expect(Attachment.fromJson({...valid, 'size': Attachment.maxSize + 1}), isNull);
    expect(Attachment.fromJson({...valid, 'kind': 'script'}), isNull);
  });

  test('voice notes carry duration and a bounded waveform', () {
    final levels = VoiceRecorder.waveform([for (var i = 0; i < 300; i++) i.isEven ? -60.0 : -5.0]);
    expect(levels, hasLength(VoiceRecorder.bars));
    expect(levels.every((level) => level >= 229), isTrue);
    expect(VoiceRecorder.waveform([]), everyElement(0));
    expect(VoiceRecorder.waveform([double.negativeInfinity, -50]).first, 0);
    final audio = Attachment.fromJson({
      'blob': 'e' * 32,
      'key': base64Encode(List.filled(32, 2)),
      'digest': 'f' * 64,
      'name': 'voice.wav',
      'mime': 'audio/wav',
      'size': 32000,
      'kind': 'audio',
      'duration_ms': 1000,
      'waveform': base64Encode(levels),
    })!;
    expect(audio.isAudio, isTrue);
    expect(audio.levels, levels);
    expect(Attachment.fromJson({...audio.toJson(), 'waveform': 'A' * 200}), isNull);
    expect(Attachment.fromJson({...audio.toJson(), 'duration_ms': -1}), isNull);
  });

  group('GIF preparation', () {
    Uint8List animatedGif() {
      final first = img.Image(width: 40, height: 20)..clear(img.ColorRgb8(255, 0, 0));
      final second = img.Image(width: 40, height: 20)..clear(img.ColorRgb8(0, 0, 255));
      first.addFrame(second);
      return img.encodeGif(first);
    }

    test('an animated GIF is sent untouched as an image with its size and a preview', () async {
      final bytes = animatedGif();
      final prepared = await PreparedFile.prepare(bytes, 'gif.gif', asImage: true);
      expect(prepared.kind, AttachmentKind.image);
      expect(prepared.mime, 'image/gif');
      expect(prepared.bytes, bytes);
      expect((prepared.width, prepared.height), (40, 20));
      expect(prepared.preview, isNotEmpty);
    });

    test('a GIF the decoder cannot read is still an image, never a file', () async {
      final bytes = Uint8List.fromList([...animatedGif().sublist(0, 13), ...List.filled(64, 0xAB)]);
      final prepared = await PreparedFile.prepare(bytes, 'gif.gif', asImage: true);
      expect(prepared.kind, AttachmentKind.image);
      expect(prepared.mime, 'image/gif');
      expect((prepared.width, prepared.height), (40, 20));
      expect(prepared.preview, isEmpty);
    });

    test('other content named .gif is not taken for a GIF', () async {
      final png = img.encodePng(img.Image(width: 8, height: 8));
      final prepared = await PreparedFile.prepare(png, 'gif.gif', asImage: true);
      expect(prepared.mime, isNot('image/gif'));
      expect(PreparedFile.isGif(Uint8List.fromList('GIF89a'.codeUnits)), isFalse);
    });
  });
}
