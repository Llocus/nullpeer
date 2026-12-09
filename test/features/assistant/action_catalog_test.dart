import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/accessibility/accessibility_service.dart';
import 'package:nullpeer/features/assistant/services/action_catalog.dart';

class FakeApp implements AppGates {
  AccessibilityPrefs _prefs = const AccessibilityPrefs();
  final downloaded = <String>{};
  final applied = <AccessibilityPrefs>[];

  @override
  AccessibilityPrefs get prefs => _prefs;
  set prefs(AccessibilityPrefs p) => _prefs = p;

  @override
  Future<void> setPrefs(AccessibilityPrefs p) async {
    _prefs = p;
    applied.add(p);
  }

  @override
  Future<void> downloadTranscriptionModel(String id) async => downloaded.add(id);

  @override
  bool transcriptionModelDownloaded(String id) => downloaded.contains(id);

  String? openedChat;
  String? calledPeer;
  bool? callWasVideo;
  String? createdServer;

  @override
  Future<void> openChat(String target) async => openedChat = target;

  @override
  Future<void> startCall(String target, {bool video = false}) async {
    calledPeer = target;
    callWasVideo = video;
  }

  @override
  Future<void> createServer(String name) async => createdServer = name;
}

void main() {
  group('textSizeAction', () {
    test('bigger from default', () {
      final app = FakeApp();
      final a = textSizeAction(app, step: 1)!;
      expect(a.id, 'text_size');
      expect(a.params['scale'], 1.25);
      expect(a.canUndo, isTrue);
    });

    test('smaller from 1.25', () {
      final app = FakeApp()..prefs = const AccessibilityPrefs(textScale: 1.25);
      final a = textSizeAction(app, step: -1)!;
      expect(a.params['scale'], 1.0);
    });

    test('to normal from 1.5', () {
      final app = FakeApp()..prefs = const AccessibilityPrefs(textScale: 1.5);
      final a = textSizeAction(app, toNormal: true)!;
      expect(a.params['scale'], 1.0);
    });

    test('already at target returns null', () {
      final app = FakeApp()..prefs = const AccessibilityPrefs(textScale: 1.0);
      expect(textSizeAction(app, toNormal: true), isNull);
    });

    test('already at max returns null', () {
      final app = FakeApp()..prefs = const AccessibilityPrefs(textScale: 2.0);
      expect(textSizeAction(app, step: 1), isNull);
    });

    test('apply and undo', () async {
      final app = FakeApp();
      final a = textSizeAction(app, step: 1)!;
      await a.apply();
      expect(app.prefs.textScale, 1.25);
      await a.undo();
      expect(app.prefs.textScale, 0); // back to default (follow system)
    });
  });

  group('toggleAction', () {
    test('high contrast on', () {
      final app = FakeApp();
      final a = toggleAction(app, 'high_contrast', true)!;
      expect(a.id, 'high_contrast');
      expect(a.params['enable'], isTrue);
    });

    test('high contrast off when already on returns null', () {
      final app = FakeApp()..prefs = const AccessibilityPrefs(highContrast: true);
      expect(toggleAction(app, 'high_contrast', true), isNull);
    });

    test('bold text', () {
      final app = FakeApp();
      final a = toggleAction(app, 'bold_text', true)!;
      expect(a.id, 'bold_text');
    });

    test('large buttons', () {
      final app = FakeApp();
      final a = toggleAction(app, 'large_buttons', true)!;
      expect(a.id, 'large_buttons');
    });

    test('calm mode', () {
      final app = FakeApp();
      final a = toggleAction(app, 'calm_mode', true)!;
      expect(a.id, 'calm_mode');
    });

    test('reduce motion', () {
      final app = FakeApp();
      final a = toggleAction(app, 'reduce_motion', true)!;
      expect(a.id, 'reduce_motion');
    });

    test('unknown id returns null', () {
      final app = FakeApp();
      expect(toggleAction(app, 'unknown', true), isNull);
    });
  });

  group('easyModeAction', () {
    test('sets all four prefs', () async {
      final app = FakeApp();
      final a = easyModeAction(app)!;
      expect(a.id, 'easy_mode');
      await a.apply();
      expect(app.prefs.textScale, 1.5);
      expect(app.prefs.boldText, isTrue);
      expect(app.prefs.largeTargets, isTrue);
      expect(app.prefs.highContrast, isTrue);
    });

    test('already in easy mode returns null', () {
      final app = FakeApp()..prefs = const AccessibilityPrefs(textScale: 1.5, boldText: true, largeTargets: true, highContrast: true);
      expect(easyModeAction(app), isNull);
    });
  });

  group('downloadTranscriptionAction', () {
    test('valid model', () {
      final app = FakeApp();
      final a = downloadTranscriptionAction(app, 'base', modelName: 'Base', sizeMb: 150)!;
      expect(a.id, 'download_transcription');
      expect(a.params['model'], 'base');
      expect(a.canUndo, isFalse);
    });

    test('invalid model returns null', () {
      final app = FakeApp();
      expect(downloadTranscriptionAction(app, 'huge', modelName: 'Huge', sizeMb: 9999), isNull);
    });

    test('already downloaded returns null', () {
      final app = FakeApp()..downloaded.add('base');
      expect(downloadTranscriptionAction(app, 'base', modelName: 'Base', sizeMb: 150), isNull);
    });

    test('apply downloads the model', () async {
      final app = FakeApp();
      final a = downloadTranscriptionAction(app, 'small', modelName: 'Small', sizeMb: 80)!;
      await a.apply();
      expect(app.downloaded, contains('small'));
    });
  });

  group('app navigation actions', () {
    test('openChatAction opens chat with target', () async {
      final app = FakeApp();
      final a = openChatAction(app, 'Alice');
      expect(a.id, 'open_chat');
      expect(a.params['target'], 'Alice');
      await a.apply();
      expect(app.openedChat, 'Alice');
    });

    test('startCallAction starts audio/video call', () async {
      final app = FakeApp();
      final aAudio = startCallAction(app, 'Bob', video: false);
      expect(aAudio.id, 'start_call');
      expect(aAudio.params['video'], isFalse);
      await aAudio.apply();
      expect(app.calledPeer, 'Bob');
      expect(app.callWasVideo, isFalse);

      final aVideo = startCallAction(app, 'Bob', video: true);
      expect(aVideo.params['video'], isTrue);
      await aVideo.apply();
      expect(app.callWasVideo, isTrue);
    });

    test('createServerAction creates server', () async {
      final app = FakeApp();
      final a = createServerAction(app, 'Gaming Zone');
      expect(a.id, 'create_server');
      expect(a.params['name'], 'Gaming Zone');
      await a.apply();
      expect(app.createdServer, 'Gaming Zone');
    });
  });
}
