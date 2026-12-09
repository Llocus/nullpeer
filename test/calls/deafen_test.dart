import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/calls/providers/call_providers.dart';
import 'package:nullpeer/features/calls/providers/device_controls.dart';
import 'package:nullpeer/features/calls/providers/group_call_providers.dart';
import 'package:nullpeer/features/servers/providers/servers_providers.dart';
import 'package:nullpeer/features/servers/services/server_voice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/app_test.dart' show FakeAuth, session;
import 'call_widgets_test.dart' show FakeCalls, FakeGroupCalls;

class NoVoice extends ServerVoiceController {
  @override
  VoiceSession? build() => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final preferences = await AppPreferences.load();
    container = ProviderContainer(
      overrides: [
        appPreferencesProvider.overrideWithValue(preferences),
        authControllerProvider.overrideWith(() => FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))),
        callControllerProvider.overrideWith(FakeCalls.new),
        groupCallControllerProvider.overrideWith(FakeGroupCalls.new),
        serverVoiceProvider.overrideWith(NoVoice.new),
      ],
    );
    addTearDown(container.dispose);
  });

  DeviceControls controls() => container.read(deviceControlsProvider);
  DeviceActions actions() => container.read(deviceActionsProvider);

  test('turning hearing off also turns the microphone off and turning it on restores it', () async {
    expect((controls().micOff, controls().deafened), (false, false));
    await actions().toggleDeafened();
    expect((controls().micOff, controls().deafened), (true, true));
    await actions().toggleDeafened();
    expect((controls().micOff, controls().deafened), (false, false));
  });

  test('a microphone that was already off stays off when hearing comes back', () async {
    await actions().toggleMicrophone();
    await actions().toggleDeafened();
    await actions().toggleDeafened();
    expect((controls().micOff, controls().deafened), (true, false));
  });

  test('turning the microphone on while deafened turns hearing on too', () async {
    await actions().toggleDeafened();
    await actions().toggleMicrophone();
    expect((controls().micOff, controls().deafened), (false, false));
  });
}
