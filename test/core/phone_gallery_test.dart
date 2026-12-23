import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/files/phone_gallery.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart' show ChatController;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Attachment attachment(String mime) => Attachment.fromJson({
    'blob': 'a' * 32,
    'key': 'AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE=',
    'nonce': 'AQEBAQEBAQEBAQEB',
    'digest': 'b' * 64,
    'name': 'file',
    'mime': mime,
    'size': 1000,
    'kind': mime.startsWith('image/') ? 'image' : 'file',
  })!;

  ChatMessage message(String mime, {bool viewOnce = false}) =>
      ChatMessage(id: '1', text: '', sentAt: 1, senderId: 'bob', viewOnce: viewOnce, attachment: attachment(mime));

  test('only lasting photos and videos belong in the gallery', () {
    expect(ChatController.belongsInGallery(message('image/jpeg'), disappearing: false), isTrue);
    expect(ChatController.belongsInGallery(message('video/mp4'), disappearing: false), isTrue);
    expect(ChatController.belongsInGallery(message('application/pdf'), disappearing: false), isFalse);
    expect(ChatController.belongsInGallery(message('audio/ogg'), disappearing: false), isFalse);
    expect(ChatController.belongsInGallery(message('image/jpeg', viewOnce: true), disappearing: false), isFalse);
    expect(ChatController.belongsInGallery(message('image/jpeg'), disappearing: true), isFalse);
  });

  test('the same media always gets the same name, and only Android is asked to save', () async {
    final at = DateTime(2026, 3, 7);
    final name = PhoneGallery.nameFor('0123456789abcdef', 'video/mp4', at);
    expect(name, 'NullPeer_20260307_0123456789ab.mp4');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('nullpeer/gallery'), (call) async {
      calls.add(call);
      return true;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(await const PhoneGallery().save('/tmp/a', name: name, mime: 'video/mp4', at: at), isFalse);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(await const PhoneGallery().save('/tmp/a', name: name, mime: 'video/mp4', at: at), isTrue);
    debugDefaultTargetPlatformOverride = null;
    expect(calls.single.arguments, containsPair('name', name));
  });
}
