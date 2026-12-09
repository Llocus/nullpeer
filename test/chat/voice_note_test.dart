import 'dart:convert';
import 'dart:typed_data';

import 'dart:io';

import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/widgets/voice_note.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nullpeer/features/transcription/providers/transcription_providers.dart';
import 'package:nullpeer/features/transcription/services/model_store.dart';

import '../transcription/transcription_test.dart' show FakeTranscripts;
import '../widgets/app_test.dart' show FakeAuth, session;

void main() {
  testWidgets('voice note shows duration and cycles the playback speed', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final preferences = await AppPreferences.load();
    final root = Directory.systemTemp.createTempSync('voice');
    addTearDown(() => root.deleteSync(recursive: true));
    final attachment = Attachment(
      blobId: 'a' * 32,
      key: base64Encode(List.filled(32, 1)),
      digest: 'b' * 64,
      name: 'voice.wav',
      mime: 'audio/wav',
      size: 64000,
      kind: AttachmentKind.audio,
      durationMs: 65000,
      waveform: base64Encode(List.filled(48, 128)),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          attachmentBytesProvider(BlobRequest(attachment, const [])).overrideWith((ref) async => Uint8List(4)),
          appPreferencesProvider.overrideWithValue(preferences),
          authControllerProvider.overrideWith(() => FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))),
          modelStoreProvider.overrideWithValue(ModelStore(client: MockClient((_) async => http.Response('', 404)), root: () async => root)),
          transcriptsProvider.overrideWith(() => FakeTranscripts(const {})),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Center(child: VoiceNote(attachment: attachment, mine: false)),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('01:05'), findsOneWidget);
    final speed = find.byKey(ValueKey('voice_speed_${attachment.blobId}'));
    expect(tester.getSize(speed).height, greaterThanOrEqualTo(32));
    expect(find.text('1x'), findsOneWidget);
    await tester.tap(speed);
    await tester.pump();
    expect(find.text('1.5x'), findsOneWidget);
    await tester.tap(speed);
    await tester.pump();
    expect(find.text('2x'), findsOneWidget);
  });
}
