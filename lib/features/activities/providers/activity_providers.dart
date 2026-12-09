import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat/models/message_content.dart';
import '../../chat/providers/chat_providers.dart';
import '../../servers/providers/servers_providers.dart';
import '../../servers/services/server_node.dart';
import '../games/activity_rules.dart';
import '../services/activity_service.dart';

class ActivityController extends Notifier<Map<String, ActivitySession>> {
  ActivityService? _service;
  StreamSubscription<void>? _changes;

  @override
  Map<String, ActivitySession> build() {
    final chat = ref.read(chatControllerProvider.notifier);
    final services = chat.activityServices.listen(_attach);
    ref.onDispose(() {
      services.cancel();
      _changes?.cancel();
    });
    _service = chat.activityService;
    _changes = _service?.changes.listen((_) => _publish());
    ref.listen(serverVoiceProvider, (previous, next) {
      if (previous == null || (next?.serverId == previous.serverId && next?.channelId == previous.channelId)) return;
      unawaited(endHostedIn(ServerNode.activityConversation(previous.serverId, previous.channelId)));
    });
    return _snapshot();
  }

  Future<void> endHostedIn(String conversation) async {
    final service = _service;
    if (service == null) return;
    for (final session in service.sessions.toList()) {
      if (session.host == service.userId && session.conversation == conversation && session.status != ActivityStatus.ended) await service.leave(session.id);
    }
  }

  void _attach(ActivityService? service) {
    _changes?.cancel();
    _service = service;
    _changes = service?.changes.listen((_) => _publish());
    _publish();
  }

  Map<String, ActivitySession> _snapshot() => {for (final session in _service?.sessions ?? const <ActivitySession>[]) session.id: session};

  void _publish() => state = _snapshot();

  Future<ActivitySession?> create(String conversation, ActivityType type, {String language = ''}) async =>
      _service?.create(conversation, type, language: language);

  Future<ActivitySession?> open(String conversation, ActivityType type, {String language = ''}) async => _service?.open(conversation, type, language: language);

  Future<void> join(ActivityContent content, {required String host, required String conversation}) async =>
      _service?.join(content, host: host, conversation: conversation);

  Future<bool> act(String id, Map<String, dynamic> action) async => await _service?.act(id, action) ?? false;

  Future<bool> guess(String id, String word) async => await _service?.guess(id, word) ?? false;

  Future<void> leave(String id) async => _service?.leave(id);
}

final activityControllerProvider = NotifierProvider<ActivityController, Map<String, ActivitySession>>(ActivityController.new);
