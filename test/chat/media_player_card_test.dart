import 'dart:convert';
import 'dart:typed_data';

import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/storage/blob_store.dart';
import 'package:nullpeer/core/storage/media_vault.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/services/media_service.dart';
import 'package:nullpeer/features/chat/services/video_probe.dart';
import 'package:nullpeer/features/chat/widgets/attachments.dart';
import 'package:nullpeer/features/chat/widgets/media_player_card.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

Attachment media(
  String name,
  String mime, {
  int size = 3 << 20,
  String kind = 'file',
  bool streamed = false,
  int width = 0,
  int height = 0,
  int durationMs = 0,
  String preview = '',
}) => Attachment.fromJson({
  'blob': 'd' * 32,
  'key': 'AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE=',
  'digest': 'e' * 64,
  'name': name,
  'mime': mime,
  'size': size,
  'kind': kind,
  if (streamed) 'streamed': true,
  if (width > 0) 'width': width,
  if (height > 0) 'height': height,
  if (durationMs > 0) 'duration_ms': durationMs,
  if (preview.isNotEmpty) 'preview': preview,
})!;

Widget wrap(Attachment attachment) => ProviderScope(
  overrides: [mediaServiceProvider.overrideWithValue(MediaService(MediaVault(MemoryBlobStore(), () async => SecretKey(List.filled(32, 2)))))],
  child: MaterialApp(
    home: Scaffold(
      body: Center(child: AttachmentView(attachment: attachment, mine: false)),
    ),
  ),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await I18n.instance.setPreference(AppLanguage.english);
  });

  test('only audio and video files get the player', () {
    expect(playableInChat(media('clip.mp4', 'video/mp4')), isTrue);
    expect(playableInChat(media('song.mp3', 'audio/mpeg')), isTrue);
    expect(playableInChat(media('notes.pdf', 'application/pdf')), isFalse);
    expect(playableInChat(media('voice.wav', 'audio/wav', kind: 'audio')), isFalse);
  });

  testWidgets('a short video shows the player and explains when the sender is offline', (tester) async {
    final clip = media('clip.mp4', 'video/mp4');
    await tester.pumpWidget(wrap(clip));
    expect(find.byKey(ValueKey('media_${clip.blobId}')), findsOneWidget);
    expect(find.text('clip.mp4'), findsOneWidget);
    expect(find.textContaining('3.0 MB'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('media_play_${clip.blobId}')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Available when the sender is online.'), findsOneWidget);
  });

  testWidgets('other files keep the download card', (tester) async {
    final document = media('notes.pdf', 'application/pdf');
    await tester.pumpWidget(wrap(document));
    expect(find.byKey(ValueKey('media_${document.blobId}')), findsNothing);
    expect(find.byKey(ValueKey('attachment_${document.blobId}')), findsOneWidget);
  });

  testWidgets('a video card follows the video shape, shows its length and the thumbnail', (tester) async {
    final jpeg = base64Encode(img.encodeJpg(img.Image(width: 18, height: 32)));
    final portrait = media('portrait.mp4', 'video/mp4', width: 1080, height: 1920, durationMs: 83000, preview: jpeg);
    await tester.pumpWidget(wrap(portrait));
    final size = tester.getSize(find.byKey(ValueKey('media_${portrait.blobId}')));
    expect(size.height, greaterThan(size.width));
    expect(find.text('01:23'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    final landscape = media('wide.mp4', 'video/mp4', width: 1920, height: 1080);
    await tester.pumpWidget(wrap(landscape));
    final wide = tester.getSize(find.byKey(ValueKey('media_${landscape.blobId}')));
    expect(wide.width, greaterThan(wide.height));
    expect(find.byType(Image), findsNothing);
  });

  test('video details from Android only keep a small JPEG thumbnail', () {
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
    final good = VideoDetails.fromMap({'durationMs': 5000, 'width': 640, 'height': 360, 'jpeg': jpeg})!;
    expect(good.durationMs, 5000);
    expect(good.preview, base64Encode(jpeg));
    expect(
      VideoDetails.fromMap({
        'durationMs': 5000,
        'jpeg': Uint8List.fromList([1, 2, 3, 4]),
      })!.preview,
      isEmpty,
    );
    expect(
      VideoDetails.fromMap({
        'jpeg': Uint8List(VideoDetails.maxPreviewBytes + 1)..setAll(0, [0xFF, 0xD8, 0xFF]),
      })!.preview,
      isEmpty,
    );
    expect(VideoDetails.fromMap({'durationMs': -4, 'width': 'x'})!.durationMs, 0);
    expect(VideoDetails.fromMap('nope'), isNull);
  });
}
