import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/platform/desktop_window.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the window reports when it loses and regains focus', () async {
    DesktopWindow.init();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const codec = StandardMethodCodec();
    Future<void> send(String method, Object? arguments) =>
        messenger.handlePlatformMessage('nullpeer/window', codec.encodeMethodCall(MethodCall(method, arguments)), (_) {});

    await send('focusChanged', false);
    expect(DesktopWindow.focused.value, isFalse);
    await send('focusChanged', true);
    expect(DesktopWindow.focused.value, isTrue);
    await send('visibilityChanged', false);
    expect(DesktopWindow.visible.value, isFalse);
    await send('visibilityChanged', true);
  });

  test('the badge shows the number up to nine and then 9+', () {
    expect(DesktopWindow.badgeLabel(0), '');
    expect(DesktopWindow.badgeLabel(3), '3');
    expect(DesktopWindow.badgeLabel(9), '9');
    expect(DesktopWindow.badgeLabel(42), '9+');
  });
}
