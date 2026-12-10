import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nullpeer/core/api_client.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/chat/services/gif_service.dart';
import 'package:nullpeer/features/chat/services/sticker_library.dart';
import 'package:nullpeer/features/chat/services/emoji_kitchen.dart';
import 'package:nullpeer/features/chat/widgets/builtin_stickers.dart';
import 'package:nullpeer/features/chat/widgets/emoji_mix.dart';
import 'package:nullpeer/features/chat/widgets/emoji_mix_bar.dart';
import 'package:nullpeer/features/chat/widgets/expressive_panel.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

Attachment image(String seed) => Attachment(
  blobId: seed * 32,
  key: base64Encode(List.filled(32, 1)),
  digest: seed * 64,
  name: 'sticker.png',
  mime: 'image/png',
  size: 10,
  kind: AttachmentKind.image,
);

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('sticker and gif content round trip and reject malformed values', () {
    expect((MessageContent.fromJson({'type': 'sticker', 'builtin': 'ghost_wave'})! as StickerContent).builtin, 'ghost_wave');
    expect(MessageContent.fromJson({'type': 'sticker'}), isA<StickerContent>());
    expect(MessageContent.fromJson({'type': 'sticker', 'builtin': 'Ghost Wave'}), isNull);
    expect(MessageContent.fromJson({'type': 'sticker', 'builtin': 7}), isNull);
    expect((MessageContent.fromJson({'type': 'gif', 'title': 'x' * 500})! as GifContent).title, hasLength(GifContent.maxTitleLength));
    expect(MessageContent.fromJson({'type': 'gif', 'title': 3}), isNull);
    expect(const StickerContent().needsImage, isTrue);
    expect(const StickerContent(builtin: 'ghost_wave').needsImage, isFalse);
    for (final pack in builtinPacks) {
      for (final sticker in pack.stickers) {
        expect(StickerContent.fromJson({'builtin': sticker.id})?.builtin, sticker.id);
        expect(builtinSticker(sticker.id), isNotNull);
      }
    }
  });

  test('every illustrated sticker ships its image and belongs to a pack', () {
    final ids = {for (final pack in builtinPacks) ...pack.stickers.map((sticker) => sticker.id)};
    for (final id in illustratedStickers) {
      expect(ids, contains(id));
      expect(File('assets/stickers/$id.webp').existsSync(), isTrue, reason: id);
    }
  });

  test('emoji mixes resolve offline ids and google kitchen urls', () {
    for (final a in EmojiMix.emojis) {
      for (final b in EmojiMix.emojis) {
        final id = EmojiMix.idFor(a, b)!;
        expect(StickerContent.fromJson({'builtin': id})?.builtin, id);
        expect(builtinSticker(id)?.look, isNotNull);
        final picture = builtinSticker(id)?.picture;
        if (picture != null) expect(File(picture).existsSync(), isTrue, reason: picture);
      }
    }
    expect(EmojiMix.idFor('❤', '🔥'), EmojiMix.idFor('❤️', '🔥'));
    expect(builtinSticker('mix_nope__fire'), isNull);

    EmojiKitchen.instance.parse('2764-fe0f|1f525|1f600\n20201001|20230301\n1.1\n\n');
    final mix = EmojiKitchen.instance.mix('🔥', '❤️')!;
    expect(mix.left, '❤️');
    expect(mix.url.toString(), 'https://www.gstatic.com/android/keyboard/emojikitchen/20230301/u2764-ufe0f/u2764-ufe0f_u1f525.png');
    expect(EmojiKitchen.trusted(mix.url), isTrue);
    expect(EmojiKitchen.trusted(Uri.parse('https://evil.test/android/keyboard/emojikitchen/a.png')), isFalse);
    expect(EmojiKitchen.instance.mix('🔥', '😀'), isNull);
    expect(EmojiKitchen.instance.partners('🔥', const ['😀', '❤️']).single.right, '🔥');

    expect(EmojiMixBar.emojisIn(' 🔥 ❤️ '), ['🔥', '❤️']);
    expect(EmojiMixBar.emojisIn('🔥 hi'), isNull);
    expect(EmojiMixBar.emojisIn('🔥🔥🔥'), isNull);
    final picks = EmojiMixBar.picks(['❤️', '🔥'], google: true);
    expect(picks.first, isA<KitchenPick>());
    expect(picks.whereType<BuiltinPick>(), hasLength(1));
    expect(builtinSticker(picks.whereType<BuiltinPick>().single.id)?.picture, 'assets/emoji_mix/fire__heart.webp');
    expect(EmojiMixBar.picks(['😀', '🐸'], google: false), isEmpty);
    expect(EmojiMixBar.picks(['🔥'], google: false).whereType<BuiltinPick>().length, greaterThan(5));
    expect(EmojiMixBar.picks(['❤️', '🔥'], google: false).whereType<KitchenPick>(), isEmpty);
  });

  test('server invite content round trip and rejects malformed values', () {
    final raw = {
      'type': 'server_invite',
      'server_id': 'srv_12345',
      'server_name': 'My Cool Server',
      'invite_url': 'nullpeer://server/abc123xyz',
      'description': 'Welcome to the server',
      'icon': 'base64icon',
    };
    final parsed = MessageContent.fromJson(raw);
    expect(parsed, isA<ServerInviteContent>());
    final invite = parsed as ServerInviteContent;
    expect(invite.serverId, 'srv_12345');
    expect(invite.serverName, 'My Cool Server');
    expect(invite.inviteUrl, 'nullpeer://server/abc123xyz');
    expect(invite.description, 'Welcome to the server');
    expect(invite.icon, 'base64icon');
    expect(invite.preview, '📨 My Cool Server');
    expect(invite.toJson(), raw);

    expect(MessageContent.fromJson({'type': 'server_invite', 'server_id': ''}), isNull);
    expect(MessageContent.fromJson({'type': 'server_invite', 'server_id': 'srv_1'}), isNull);
  });

  test('the sticker library persists, deduplicates, searches words and enforces its limit', () async {
    final library = StickerLibrary('alice');
    final first = await library.add(image('a'), words: '  good   morning  ');
    expect(first.words, 'good morning');
    expect((await library.add(image('a'))).id, first.id);
    await library.add(image('b'));
    await library.setWords(first.id, 'hello ' * 30);

    final reloaded = await StickerLibrary('alice').load();
    expect(reloaded, hasLength(2));
    expect(reloaded.firstWhere((sticker) => sticker.id == first.id).words, 'hello ' * 9 + 'hello');
    expect(await StickerLibrary('bob').load(), isEmpty);

    expect(await library.remove(first.id), isNotNull);
    expect(await library.load(), hasLength(1));
    await expectLater(
      library.add(
        Attachment(
          blobId: 'c' * 32,
          key: base64Encode(List.filled(32, 1)),
          digest: 'c' * 64,
          name: 'a.pdf',
          mime: 'application/pdf',
          size: 1,
          kind: AttachmentKind.file,
        ),
      ),
      throwsA(isA<StickerFailure>()),
    );

    final full = StickerLibrary('carol');
    for (var index = 0; index < StickerLibrary.maxStickers; index++) {
      await full.add(
        Attachment(
          blobId: index.toRadixString(16).padLeft(32, '0'),
          key: base64Encode(List.filled(32, 1)),
          digest: index.toRadixString(16).padLeft(64, '0'),
          name: 's.png',
          mime: 'image/png',
          size: 1,
          kind: AttachmentKind.image,
        ),
      );
    }
    await expectLater(full.add(image('d')), throwsA(isA<StickerFailure>().having((error) => error.code, 'code', 'ERR_STICKER_LIMIT')));
  });

  test('stickers are resized to 512 pixels, keep animation and drop metadata', () async {
    final photo = img.Image(width: 1200, height: 600)..exif.imageIfd['Make'] = 'Spy';
    final still = await StickerLibrary.prepare(img.encodeJpg(photo));
    expect(still.mime, 'image/png');
    expect((still.width, still.height), (512, 256));
    expect(img.decodePng(still.bytes)!.exif.isEmpty, isTrue);

    final animation = img.Image(width: 64, height: 64);
    animation.addFrame(img.Image(width: 64, height: 64));
    final gif = await StickerLibrary.prepare(img.encodeGif(animation));
    expect(gif.mime, 'image/gif');
    expect(img.decodeGif(gif.bytes)!.numFrames, greaterThan(1));

    await expectLater(StickerLibrary.prepare(Uint8List.fromList(utf8.encode('not an image'))), throwsA(isA<StickerFailure>()));
  });

  test('gif search goes through the backend and the files come straight from giphy without the session token', () async {
    final searches = <Uri>[];
    final api = ApiClient(
      'http://test',
      client: MockClient((request) async {
        searches.add(request.url);
        return http.Response(
          jsonEncode({
            'gifs': [
              {
                'id': 'abc123',
                'title': 'Dance',
                'width': 200,
                'height': 100,
                'preview': 'https://media2.giphy.com/media/abc123/200.gif',
                'full': 'https://media2.giphy.com/media/abc123/giphy.gif',
              },
              {'id': 'evil', 'title': 'bad', 'width': 1, 'height': 1, 'preview': 'https://169.254.169.254/a.gif', 'full': 'https://media.giphy.com/a.gif'},
              {'id': '../x', 'title': 'bad', 'width': 1, 'height': 1, 'preview': 'https://media.giphy.com/a.gif', 'full': 'https://media.giphy.com/b.gif'},
            ],
          }),
          200,
        );
      }),
    );
    final downloads = <http.BaseRequest>[];
    final service = GifService(
      api,
      client: MockClient((request) async {
        downloads.add(request);
        if (request.url.path.endsWith('/missing/giphy.gif')) return http.Response('', 404);
        if (request.url.path.endsWith('/giphy.gif')) return http.Response('<html>', 200, headers: {'content-type': 'text/html'});
        return http.Response.bytes([71, 73, 70], 200, headers: {'content-type': 'image/gif'});
      }),
    );
    final gifs = await service.search('  happy dance ', language: 'pt');
    expect(gifs.map((gif) => gif.id), ['abc123']);
    expect(gifs.single.aspectRatio, 2);
    expect(searches.single.queryParameters, {'q': 'happy dance', 'lang': 'pt'});
    expect(await service.preview(gifs.single), [71, 73, 70]);
    await service.preview(gifs.single);
    expect(downloads, hasLength(1));
    expect(downloads.single.url.host, 'media2.giphy.com');
    expect(downloads.single.headers.keys.map((key) => key.toLowerCase()), isNot(contains('authorization')));
    await expectLater(service.full(gifs.single), throwsA(isA<ApiException>().having((error) => error.statusCode, 'status', 502)));
    await expectLater(
      service.full(const GifResult(id: 'missing', title: '', width: 0, height: 0)),
      throwsA(isA<ApiException>().having((error) => error.statusCode, 'status', 404)),
    );
  });
}
