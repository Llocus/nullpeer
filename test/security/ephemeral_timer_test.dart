import 'package:flutter_test/flutter_test.dart';

import 'package:nullpeer/features/security/services/ephemeral_timer_service.dart';

class MemoryEphemeralStore implements EphemeralStore {
  List<Map<String, dynamic>> items = [];

  @override
  Future<List<Map<String, dynamic>>> read() async => items;

  @override
  Future<void> write(List<Map<String, dynamic>> items) async {
    this.items = items;
  }
}

void main() {
  late MemoryEphemeralStore store;
  late EphemeralTimerService service;

  setUp(() {
    store = MemoryEphemeralStore();
    service = EphemeralTimerService(store);
  });

  tearDown(() {
    service.stop();
  });

  test('EphemeralDuration labels and durations', () {
    expect(EphemeralDuration.oneHour.label, '1 hour');
    expect(EphemeralDuration.oneHour.duration, const Duration(hours: 1));
    expect(EphemeralDuration.twentyFourHours.label, '24 hours');
    expect(EphemeralDuration.twentyFourHours.duration, const Duration(hours: 24));
    expect(EphemeralDuration.sevenDays.label, '7 days');
    expect(EphemeralDuration.sevenDays.duration, const Duration(days: 7));
  });

  test('EphemeralMessage expiresAt is sentAt + duration', () {
    final sent = DateTime(2026, 1, 1, 12, 0, 0);
    final msg = EphemeralMessage(id: '1', senderId: 'alice', content: 'hello', sentAt: sent, duration: EphemeralDuration.oneHour);
    expect(msg.expiresAt, DateTime(2026, 1, 1, 13, 0, 0));
  });

  test('EphemeralMessage markRead and delete', () {
    final msg = EphemeralMessage(id: '1', senderId: 'alice', content: 'hello', sentAt: DateTime.now(), duration: EphemeralDuration.oneHour);
    expect(msg.isRead, isFalse);
    expect(msg.isDeleted, isFalse);

    msg.markRead();
    expect(msg.isRead, isTrue);

    msg.delete();
    expect(msg.isDeleted, isTrue);
  });

  test('EphemeralMessage shouldDelete returns true when deleted', () {
    final msg = EphemeralMessage(id: '1', senderId: 'alice', content: 'hello', sentAt: DateTime.now(), duration: EphemeralDuration.oneHour);
    expect(msg.shouldDelete(DateTime.now()), isFalse);

    msg.delete();
    expect(msg.shouldDelete(DateTime.now()), isTrue);
  });

  test('EphemeralMessage shouldDelete returns true when read and expired', () {
    final sent = DateTime(2026, 1, 1, 12, 0, 0);
    final msg = EphemeralMessage(id: '1', senderId: 'alice', content: 'hello', sentAt: sent, duration: EphemeralDuration.oneHour);
    msg.markRead();

    expect(msg.shouldDelete(DateTime(2026, 1, 1, 12, 30, 0)), isFalse);
    expect(msg.shouldDelete(DateTime(2026, 1, 1, 13, 0, 1)), isTrue);
  });

  test('EphemeralMessage shouldDelete returns false when unread and expired', () {
    final sent = DateTime(2026, 1, 1, 12, 0, 0);
    final msg = EphemeralMessage(id: '1', senderId: 'alice', content: 'hello', sentAt: sent, duration: EphemeralDuration.oneHour);
    expect(msg.shouldDelete(DateTime(2026, 1, 1, 13, 0, 1)), isFalse);
  });

  test('add creates a message and persists it', () {
    service.add(id: '1', senderId: 'alice', content: 'hello', duration: EphemeralDuration.oneHour);

    expect(service.messages.length, 1);
    expect(service.get('1'), isNotNull);
    expect(store.items.length, 1);
  });

  test('markRead marks the message as read and persists it', () {
    service.add(id: '1', senderId: 'alice', content: 'hello', duration: EphemeralDuration.oneHour);

    service.markRead('1');
    expect(service.get('1')!.isRead, isTrue);
    expect(store.items.first['read'], isTrue);
  });

  test('delete removes the message and persists it', () {
    service.add(id: '1', senderId: 'alice', content: 'hello', duration: EphemeralDuration.oneHour);

    service.delete('1');
    expect(service.messages.isEmpty, isTrue);
    expect(store.items.isEmpty, isTrue);
  });

  test('purgeExpired removes read and expired messages', () {
    final sent = DateTime(2026, 1, 1, 12, 0, 0);
    service.add(id: '1', senderId: 'alice', content: 'hello', duration: EphemeralDuration.oneHour, sentAt: sent);
    service.markRead('1');

    expect(service.purgeExpired(), 1);
    expect(service.messages.isEmpty, isTrue);
  });

  test('purgeExpired keeps unread expired messages', () {
    final sent = DateTime(2026, 1, 1, 12, 0, 0);
    service.add(id: '1', senderId: 'alice', content: 'hello', duration: EphemeralDuration.oneHour, sentAt: sent);

    expect(service.purgeExpired(), 0);
    expect(service.messages.length, 1);
  });

  test('load reads messages from the store', () async {
    store.items = [
      {'id': '1', 'sender_id': 'alice', 'content': 'hello', 'sent_at': DateTime(2026, 1, 1, 12, 0, 0).toIso8601String(), 'duration': 0, 'read': true},
    ];

    await service.load();
    expect(service.messages.length, 1);
    expect(service.get('1')!.isRead, isTrue);
    expect(service.get('1')!.content, 'hello');
  });

  test('start and stop manage the cleanup timer', () {
    service.start();
    service.stop();
  });
}
