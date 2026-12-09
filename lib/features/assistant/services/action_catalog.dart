library;

import 'dart:async';

import '../../../core/accessibility/accessibility_service.dart';

abstract class AppGates {
  AccessibilityPrefs get prefs;
  Future<void> setPrefs(AccessibilityPrefs p);

  Future<void> downloadTranscriptionModel(String id);
  bool transcriptionModelDownloaded(String id);

  Future<void> openChat(String target) async {}

  Future<void> startCall(String target, {bool video = false}) async {}

  Future<void> createServer(String name) async {}
}

class AssistantAction {
  final String id;

  final String summary;

  final Map<String, Object> params;

  final Future<void> Function() _apply;
  final Future<void> Function()? _undo;

  const AssistantAction._(this.id, this.summary, this.params, this._apply, this._undo);

  bool get canUndo => _undo != null;
  Future<void> apply() => _apply();
  Future<void> undo() async => _undo?.call();
}

const List<double> assistantScales = [1.0, 1.25, 1.5, 2.0];

String _pct(double e) => '${(e * 100).round()}%';

AssistantAction? _changePrefs(
  AppGates app,
  String id,
  String summary,
  AccessibilityPrefs Function(AccessibilityPrefs) change, {
  Map<String, Object> params = const {},
}) {
  final before = app.prefs;
  final after = change(before);
  if (after == before) return null;
  return AssistantAction._(id, summary, params, () => app.setPrefs(after), () => app.setPrefs(before));
}

AssistantAction? textSizeAction(AppGates app, {int step = 0, bool toNormal = false}) {
  final current = app.prefs.textScale == 0 ? 1.0 : app.prefs.textScale;
  double target;
  if (toNormal) {
    target = 1.0;
  } else {
    final i = assistantScales.indexOf(current);
    final base = i == -1 ? assistantScales.lastIndexWhere((e) => e <= current).clamp(0, assistantScales.length - 1) : i;
    target = assistantScales[(base + step).clamp(0, assistantScales.length - 1)];
  }
  if (!AccessibilityPrefs.availableScales.contains(target)) {
    return null;
  }
  return _changePrefs(
    app,
    'text_size',
    toNormal ? 'Return text to normal size?' : 'Change text size to ${_pct(target)}?',
    (p) => p.copyWith(textScale: target),
    params: {'scale': target},
  );
}

AssistantAction? toggleAction(AppGates app, String id, bool enable) {
  switch (id) {
    case 'high_contrast':
      return _changePrefs(
        app,
        id,
        enable ? 'Turn on high contrast?' : 'Turn off high contrast?',
        (p) => p.copyWith(highContrast: enable),
        params: {'enable': enable},
      );
    case 'bold_text':
      return _changePrefs(app, id, enable ? 'Make text bold?' : 'Remove bold from text?', (p) => p.copyWith(boldText: enable), params: {'enable': enable});
    case 'large_buttons':
      return _changePrefs(
        app,
        id,
        enable ? 'Make buttons larger?' : 'Return buttons to normal size?',
        (p) => p.copyWith(largeTargets: enable),
        params: {'enable': enable},
      );
    case 'calm_mode':
      return _changePrefs(
        app,
        id,
        enable ? 'Turn on calm mode (no sounds, vibration, or animations)?' : 'Turn off calm mode?',
        (p) => p.copyWith(calmMode: enable),
        params: {'enable': enable},
      );
    case 'reduce_motion':
      return _changePrefs(
        app,
        id,
        enable ? 'Reduce animations and motion?' : 'Return animations?',
        (p) => p.copyWith(reduceMotion: enable),
        params: {'enable': enable},
      );
  }
  return null;
}

AssistantAction? easyModeAction(AppGates app) => _changePrefs(
  app,
  'easy_mode',
  'Turn on easy mode? (large text, bold, large buttons, and high contrast)',
  (p) => p.copyWith(textScale: 1.5, boldText: true, largeTargets: true, highContrast: true),
);

AssistantAction? downloadTranscriptionAction(AppGates app, String model, {required String modelName, required int sizeMb}) {
  if (model != 'base' && model != 'small') return null;
  if (app.transcriptionModelDownloaded(model)) return null;
  return AssistantAction._(
    'download_transcription',
    'Download the "$modelName" transcription model (about $sizeMb MB)? It will transcribe your audio on the device.',
    {'model': model},
    () => app.downloadTranscriptionModel(model),
    null,
  );
}

AssistantAction openChatAction(AppGates app, String target) =>
    AssistantAction._('open_chat', 'Open conversation with "$target"?', {'target': target}, () => app.openChat(target), null);

AssistantAction startCallAction(AppGates app, String target, {bool video = false}) => AssistantAction._(
  'start_call',
  video ? 'Start video call with "$target"?' : 'Call "$target"?',
  {'target': target, 'video': video},
  () => app.startCall(target, video: video),
  null,
);

AssistantAction createServerAction(AppGates app, String name) =>
    AssistantAction._('create_server', 'Create new server "$name"?', {'name': name}, () => app.createServer(name), null);
