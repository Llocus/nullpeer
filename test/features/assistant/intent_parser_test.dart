import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/accessibility/accessibility_service.dart';
import 'package:nullpeer/features/assistant/services/action_catalog.dart';
import 'package:nullpeer/features/assistant/services/intent_parser.dart';

class FakeApp implements AppGates {
  AccessibilityPrefs _prefs = const AccessibilityPrefs();
  @override
  AccessibilityPrefs get prefs => _prefs;
  set prefs(AccessibilityPrefs p) => _prefs = p;
  @override
  Future<void> setPrefs(AccessibilityPrefs p) async => _prefs = p;
  @override
  Future<void> downloadTranscriptionModel(String id) async {}
  @override
  bool transcriptionModelDownloaded(String id) => false;
  @override
  Future<void> openChat(String target) async {}
  @override
  Future<void> startCall(String target, {bool video = false}) async {}
  @override
  Future<void> createServer(String name) async {}
}

void main() {
  final app = FakeApp();

  group('stripAccents', () {
    test('removes accents and lowercases', () {
      expect(stripAccents('Ação'), 'acao');
      expect(stripAccents('NÃO'), 'nao');
      expect(stripAccents('çã'), 'ca');
    });
  });

  group('parseIntent — text size', () {
    test('bigger text (Portuguese)', () {
      final a = parseIntent('aumente o texto', app);
      expect(a.first.id, 'text_size');
      expect(a.first.params['scale'], greaterThan(1.0));
    });

    test('bigger text (English)', () {
      final a = parseIntent('make the text bigger', app);
      expect(a.first.id, 'text_size');
    });

    test('smaller text is a complaint → bigger', () {
      final a = parseIntent('o texto está pequeno', app);
      expect(a.first.params['scale'], greaterThan(1.0));
    });

    test('shrink the text → smaller', () {
      app.prefs = const AccessibilityPrefs(textScale: 1.5);
      final a = parseIntent('diminua o texto', app);
      expect(a.first.params['scale'], lessThan(1.5));
    });

    test('normal text size (from 1.5)', () {
      app.prefs = const AccessibilityPrefs(textScale: 1.5);
      final a = parseIntent('volte o texto ao normal', app);
      expect(a.first.params['scale'], 1.0);
    });

    test('cant see → bigger + contrast', () {
      final a = parseIntent('não enxergo bem', app);
      final ids = a.map((x) => x.id).toSet();
      expect(ids, containsAll(['text_size', 'high_contrast']));
    });
  });

  group('parseIntent — toggles', () {
    test('high contrast on', () {
      final a = parseIntent('ligar o contraste', app);
      expect(a.first.id, 'high_contrast');
      expect(a.first.params['enable'], isTrue);
    });

    test('high contrast off', () {
      app.prefs = const AccessibilityPrefs(highContrast: true);
      final a = parseIntent('desligar o contraste', app);
      expect(a.first.id, 'high_contrast');
      expect(a.first.params['enable'], isFalse);
    });

    test('bold text', () {
      final a = parseIntent('deixar o texto em negrito', app);
      expect(a.first.id, 'bold_text');
    });

    test('large buttons', () {
      final a = parseIntent('aumentar os botões', app);
      expect(a.first.id, 'large_buttons');
    });

    test('calm mode', () {
      final a = parseIntent('ligar o modo calmo', app);
      expect(a.first.id, 'calm_mode');
    });

    test('reduce motion', () {
      final a = parseIntent('remover as animações', app);
      expect(a.first.id, 'reduce_motion');
    });
  });

  group('parseIntent — easy mode', () {
    test('elderly → easy mode', () {
      final a = parseIntent('minha mãe usa o celular', app);
      expect(a.any((x) => x.id == 'easy_mode'), isTrue);
    });

    test('easy mode keyword', () {
      final a = parseIntent('modo fácil', app);
      expect(a.any((x) => x.id == 'easy_mode'), isTrue);
    });
  });

  group('parseIntent — transcription', () {
    test('transcribe audio → download model', () {
      final a = parseIntent('transcrever o áudio', app, transcription: {'base': (name: 'Base', sizeMb: 150), 'small': (name: 'Small', sizeMb: 80)});
      expect(a.first.id, 'download_transcription');
      expect(a.first.params['model'], 'base');
    });

    test('precise transcription → small model', () {
      final a = parseIntent('transcrição precisa', app, transcription: {'base': (name: 'Base', sizeMb: 150), 'small': (name: 'Small', sizeMb: 80)});
      expect(a.first.params['model'], 'small');
    });
  });

  group('parseIntent — empty and dedup', () {
    test('empty request returns empty list', () {
      expect(parseIntent('', app), isEmpty);
    });

    test('whitespace-only returns empty list', () {
      expect(parseIntent('   ', app), isEmpty);
    });

    test('no duplicate ids', () {
      final a = parseIntent('aumente o texto e ligue o contraste', app);
      final ids = a.map((x) => x.id).toList();
      expect(ids.toSet().length, ids.length);
    });
  });

  group('parseIntent — chat, calls and servers', () {
    test('open chat with person (English and Portuguese)', () {
      final en = parseIntent('chat with Alice', app);
      expect(en.any((a) => a.id == 'open_chat' && a.params['target'] == 'Alice'), isTrue);

      final pt = parseIntent('abrir conversa com Bob', app);
      expect(pt.any((a) => a.id == 'open_chat' && a.params['target'] == 'Bob'), isTrue);
    });

    test('start call with person', () {
      final audio = parseIntent('ligar para Carlos', app);
      expect(audio.any((a) => a.id == 'start_call' && a.params['target'] == 'Carlos' && a.params['video'] == false), isTrue);

      final video = parseIntent('video call Dave', app);
      expect(video.any((a) => a.id == 'start_call' && a.params['target'] == 'Dave' && a.params['video'] == true), isTrue);
    });

    test('create server', () {
      final srv = parseIntent('criar servidor Gaming', app);
      expect(srv.any((a) => a.id == 'create_server' && a.params['name'] == 'Gaming'), isTrue);

      final srvEn = parseIntent('create new server Devs', app);
      expect(srvEn.any((a) => a.id == 'create_server' && a.params['name'] == 'Devs'), isTrue);
    });
  });
}
