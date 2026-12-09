import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/core/theme.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/transcription/providers/transcription_providers.dart';
import 'package:nullpeer/features/transcription/services/model_store.dart';
import 'package:nullpeer/features/transcription/services/wav_reader.dart';
import 'package:nullpeer/features/transcription/widgets/transcript_panel.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/app_test.dart' show FakeAuth, session;

Uint8List wav(List<int> samples, {int rate = 16000, int channels = 1}) {
  final data = ByteData(44 + samples.length * 2);
  void tag(int offset, String value) {
    for (var index = 0; index < 4; index++) {
      data.setUint8(offset + index, value.codeUnitAt(index));
    }
  }

  tag(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, channels, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * channels * 2, Endian.little);
  data.setUint16(32, channels * 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (final (index, sample) in samples.indexed) {
    data.setInt16(44 + index * 2, sample, Endian.little);
  }
  return data.buffer.asUint8List();
}

final payload = utf8.encode('tiny whisper model');

TranscriptionModel tinyModel({String? digest, int? size}) =>
    TranscriptionModel(id: 'fast', file: 'tiny.bin', sha256: digest ?? sha256.convert(payload).toString(), size: size ?? payload.length);

class FakeTranscripts extends TranscriptStore {
  FakeTranscripts(this.initial);

  final Map<String, String> initial;

  @override
  Map<String, String> build() => initial;
}

const voice = Attachment(
  blobId: '0123456789abcdef0123456789abcdef',
  key: 'k',
  digest: 'd',
  name: 'voice.wav',
  mime: 'audio/wav',
  size: 10,
  kind: AttachmentKind.audio,
  transcript: 'hello from the other side of a very long voice message that keeps going',
);

void main() {
  group('wav reader', () {
    test('reads 16 kHz mono as normalized samples', () {
      final samples = wavToSamples(wav([0, 16384, -32768]))!;
      expect(samples, [0, 0.5, -1]);
    });

    test('mixes stereo down and resamples to 16 kHz', () {
      final samples = wavToSamples(wav([16384, 0, 16384, 0, 16384, 0, 16384, 0], rate: 8000, channels: 2))!;
      expect(samples.length, 8);
      expect(samples.every((value) => (value - 0.25).abs() < 1e-6), isTrue);
    });

    test('rejects files that are not 16-bit PCM wave', () {
      expect(wavToSamples(Uint8List(10)), isNull);
      final broken = wav([1, 2]);
      broken[8] = 0x58;
      expect(wavToSamples(broken), isNull);
      final float = wav([1, 2]);
      float[20] = 3;
      expect(wavToSamples(float), isNull);
    });
  });

  group('model store', () {
    late Directory root;

    setUp(() async => root = await Directory.systemTemp.createTemp('models'));
    tearDown(() async => root.delete(recursive: true));

    ModelStore store(http.Client client) => ModelStore(client: client, root: () async => root);

    test('installs a model whose digest matches', () async {
      final requested = <Uri>[];
      final models = store(
        MockClient((request) async {
          requested.add(request.url);
          return http.Response.bytes(payload, 200);
        }),
      );
      final model = tinyModel();
      final download = ModelDownload(model);
      final progress = <double>[];
      download.progress.listen(progress.add);
      await models.download(download);
      expect(await models.installed(model), isTrue);
      expect(requested.single.host, 'huggingface.co');
      expect(progress.last, 1);
      await models.remove(model);
      expect(await models.installed(model), isFalse);
    });

    test('discards a download whose digest does not match', () async {
      final models = store(MockClient((_) async => http.Response.bytes(payload, 200)));
      final model = tinyModel(digest: '0' * 64);
      await expectLater(models.download(ModelDownload(model)), throwsA(isA<ModelDownloadException>().having((e) => e.code, 'code', 'integrity')));
      expect(await models.installed(model), isFalse);
      expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
    });

    test('stops when the server sends more than expected', () async {
      final models = store(MockClient((_) async => http.Response.bytes(payload, 200)));
      await expectLater(models.download(ModelDownload(tinyModel(size: 4))), throwsA(isA<ModelDownloadException>().having((e) => e.code, 'code', 'size')));
    });

    test('reports a cancelled download and http failures', () async {
      final models = store(MockClient((_) async => http.Response.bytes(payload, 200)));
      final download = ModelDownload(tinyModel())..cancelled = true;
      await expectLater(models.download(download), throwsA(isA<ModelDownloadException>().having((e) => e.code, 'code', 'cancelled')));
      expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
      final missing = store(MockClient((_) async => http.Response('', 404)));
      await expectLater(missing.download(ModelDownload(tinyModel())), throwsA(isA<ModelDownloadException>().having((e) => e.code, 'code', 'http_404')));
    });
  });

  group('transcript panel', () {
    late AppPreferences preferences;
    late Directory root;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      preferences = await AppPreferences.load();
      await I18n.instance.setPreference(AppLanguage.english);
      root = Directory.systemTemp.createTempSync('panel');
    });
    tearDown(() => root.deleteSync(recursive: true));

    Widget wrap(Widget child, {Map<String, String> transcripts = const {}}) => ProviderScope(
      overrides: [
        appPreferencesProvider.overrideWithValue(preferences),
        authControllerProvider.overrideWith(() => FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))),
        modelStoreProvider.overrideWithValue(ModelStore(client: MockClient((_) async => http.Response('', 404)), root: () async => root)),
        transcriptsProvider.overrideWith(() => FakeTranscripts(transcripts)),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(body: SizedBox(width: 300, child: child)),
      ),
    );

    testWidgets('shows the sent transcript and expands it on tap', (tester) async {
      await tester.pumpWidget(wrap(TranscriptPanel(attachment: voice, bytes: null, mine: false)));
      await tester.pump();
      expect(find.byKey(ValueKey('transcricao_abrir_${voice.blobId}')), findsOneWidget);
      expect(find.text('Transcript'), findsOneWidget);
      expect(find.byKey(ValueKey('transcricao_texto_${voice.blobId}')), findsNothing);
      await tester.tap(find.byKey(ValueKey('transcricao_abrir_${voice.blobId}')));
      await tester.pump();
      expect(find.byKey(ValueKey('transcricao_texto_${voice.blobId}')), findsOneWidget);
      expect(find.byKey(ValueKey('transcricao_copiar_${voice.blobId}')), findsOneWidget);
    });

    testWidgets('falls back to a local transcript and hides the button without a model', (tester) async {
      const plain = Attachment(
        blobId: 'ffffffffffffffffffffffffffffffff',
        key: 'k',
        digest: 'd',
        name: 'a.wav',
        mime: 'audio/wav',
        size: 1,
        kind: AttachmentKind.audio,
      );
      await tester.pumpWidget(
        wrap(
          TranscriptPanel(attachment: plain, bytes: wav([0]), mine: true),
          transcripts: {plain.blobId: 'saved locally'},
        ),
      );
      await tester.pump();
      expect(find.byKey(ValueKey('transcricao_abrir_${plain.blobId}')), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('transcricao_abrir_${plain.blobId}')));
      await tester.pump();
      expect(find.byKey(ValueKey('transcricao_texto_${plain.blobId}')), findsOneWidget);
      await tester.pumpWidget(wrap(TranscriptPanel(attachment: plain, bytes: wav([0]), mine: true)));
      await tester.pump();
      expect(find.byKey(ValueKey('transcricao_transcrever_${plain.blobId}')), findsNothing);
    });
  });
}
