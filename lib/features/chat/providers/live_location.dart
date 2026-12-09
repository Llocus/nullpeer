import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../models/chat_message.dart';
import 'chat_providers.dart';

class LiveLocationController extends Notifier<Set<String>> {
  static const minimumInterval = Duration(seconds: 15);

  final Map<String, StreamSubscription<Position>> _streams = {};
  final Map<String, Timer> _timers = {};
  final Map<String, DateTime> _sent = {};

  @override
  Set<String> build() {
    ref.onDispose(() {
      for (final stream in _streams.values) {
        unawaited(stream.cancel());
      }
      for (final timer in _timers.values) {
        timer.cancel();
      }
    });
    return const {};
  }

  bool sharing(String messageId) => state.contains(messageId);

  void start(String peerId, String messageId, DateTime until) {
    if (state.contains(messageId)) return;
    final remaining = until.difference(DateTime.now());
    if (remaining <= Duration.zero) return;
    final chat = ref.read(chatControllerProvider.notifier);
    _sent[messageId] = DateTime.now();
    _streams[messageId] = Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 25)).listen(
      (position) {
        final now = DateTime.now();
        final last = _sent[messageId];
        if (last != null && now.difference(last) < minimumInterval) return;
        _sent[messageId] = now;
        unawaited(chat.updateLocation(peerId, messageId, latitude: position.latitude, longitude: position.longitude, accuracy: position.accuracy));
      },
      onError: (Object _) => unawaited(stop(peerId, messageId)),
      cancelOnError: true,
    );
    _timers[messageId] = Timer(remaining, () => unawaited(stop(peerId, messageId)));
    state = {...state, messageId};
  }

  Future<void> stop(String peerId, String messageId) async {
    _timers.remove(messageId)?.cancel();
    await _streams.remove(messageId)?.cancel();
    _sent.remove(messageId);
    if (state.contains(messageId)) state = {...state}..remove(messageId);
    await ref.read(chatControllerProvider.notifier).updateLocation(peerId, messageId, end: true);
  }
}

final liveLocationProvider = NotifierProvider<LiveLocationController, Set<String>>(LiveLocationController.new);

final liveMessageProvider = Provider.family<({String peerId, ChatMessage message})?, String>((ref, messageId) {
  final conversations = ref.watch(chatControllerProvider.select((state) => state.conversations));
  for (final entry in conversations.entries) {
    for (final message in entry.value.reversed) {
      if (message.id == messageId) return (peerId: entry.key, message: message);
    }
  }
  return null;
});
