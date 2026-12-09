import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/preferences/preferences_provider.dart';
import '../../auth/providers/auth_providers.dart';
import '../../servers/providers/servers_providers.dart';
import '../models/call.dart';
import 'call_providers.dart';
import 'group_call_providers.dart';

enum DeviceSession { none, call, group, voice }

class DeviceControls {
  const DeviceControls({this.micOff = false, this.deafened = false, this.cameraOff = true, this.session = DeviceSession.none});

  final bool micOff;
  final bool deafened;
  final bool cameraOff;
  final DeviceSession session;

  bool get inSession => session != DeviceSession.none;
}

class AudioPreferenceController extends Notifier<AudioDefaults> {
  bool? micOffBeforeDeafen;

  String get _userId => ref.read(authControllerProvider).session?.userId ?? '';

  @override
  AudioDefaults build() {
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final preferences = ref.read(appPreferencesProvider);
    return (micOff: preferences.microphoneOff(userId), deafened: preferences.audioDeafened(userId));
  }

  Future<void> save({bool? micOff, bool? deafened}) async {
    final next = (micOff: micOff ?? state.micOff, deafened: deafened ?? state.deafened);
    if (next == state) return;
    state = next;
    final preferences = ref.read(appPreferencesProvider);
    await preferences.setMicrophoneOff(_userId, next.micOff);
    await preferences.setAudioDeafened(_userId, next.deafened);
  }
}

final audioPreferenceProvider = NotifierProvider<AudioPreferenceController, AudioDefaults>(AudioPreferenceController.new);

final deviceControlsProvider = Provider<DeviceControls>((ref) {
  final call = ref.watch(callControllerProvider);
  if (call != null && call.live) {
    return DeviceControls(micOff: call.micOff, deafened: call.deafened, cameraOff: call.cameraOff, session: DeviceSession.call);
  }
  final group = ref.watch(groupCallControllerProvider);
  if (group != null && group.joined) {
    return DeviceControls(micOff: group.micOff, deafened: group.deafened, cameraOff: group.cameraOff, session: DeviceSession.group);
  }
  final voice = ref.watch(serverVoiceProvider);
  if (voice != null) {
    return DeviceControls(micOff: voice.micOff, deafened: voice.deafened, cameraOff: !voice.camera, session: DeviceSession.voice);
  }
  final saved = ref.watch(audioPreferenceProvider);
  return DeviceControls(micOff: saved.micOff, deafened: saved.deafened);
});

class DeviceActions {
  const DeviceActions(this._ref);

  final Ref _ref;

  Future<void> _applyMicrophone(DeviceSession session, bool micOff) async {
    switch (session) {
      case DeviceSession.call:
        await _ref.read(callControllerProvider.notifier).service?.setMicrophone(!micOff);
      case DeviceSession.group:
        await _ref.read(groupCallControllerProvider.notifier).service?.setMicrophone(!micOff);
      case DeviceSession.voice:
        await _ref.read(serversHubProvider)?.voice.setMicrophone(!micOff);
      case DeviceSession.none:
        break;
    }
  }

  Future<void> _applyDeafened(DeviceSession session, bool deafened) async {
    switch (session) {
      case DeviceSession.call:
        _ref.read(callControllerProvider.notifier).service?.setDeafened(deafened);
      case DeviceSession.group:
        _ref.read(groupCallControllerProvider.notifier).service?.setDeafened(deafened);
      case DeviceSession.voice:
        await _ref.read(serversHubProvider)?.voice.setDeafened(deafened);
      case DeviceSession.none:
        break;
    }
  }

  Future<void> toggleMicrophone() async {
    final controls = _ref.read(deviceControlsProvider);
    final preference = _ref.read(audioPreferenceProvider.notifier);
    final micOff = !controls.micOff;
    if (!micOff && controls.deafened) {
      preference.micOffBeforeDeafen = null;
      await preference.save(micOff: false, deafened: false);
      await _applyDeafened(controls.session, false);
    } else {
      await preference.save(micOff: micOff);
    }
    await _applyMicrophone(controls.session, micOff);
  }

  Future<void> toggleDeafened() async {
    final controls = _ref.read(deviceControlsProvider);
    final preference = _ref.read(audioPreferenceProvider.notifier);
    if (!controls.deafened) {
      preference.micOffBeforeDeafen = controls.micOff;
      await preference.save(micOff: true, deafened: true);
      await _applyDeafened(controls.session, true);
      if (!controls.micOff) await _applyMicrophone(controls.session, true);
      return;
    }
    final micOff = preference.micOffBeforeDeafen ?? controls.micOff;
    preference.micOffBeforeDeafen = null;
    await preference.save(micOff: micOff, deafened: false);
    await _applyDeafened(controls.session, false);
    if (micOff != controls.micOff) await _applyMicrophone(controls.session, micOff);
  }

  Future<bool> toggleCamera() async {
    final controls = _ref.read(deviceControlsProvider);
    final enable = controls.cameraOff;
    return switch (controls.session) {
      DeviceSession.call => await _ref.read(callControllerProvider.notifier).service?.setCamera(enable) ?? false,
      DeviceSession.group => await _ref.read(groupCallControllerProvider.notifier).service?.setCamera(enable) ?? false,
      DeviceSession.voice => await _ref.read(serversHubProvider)?.voice.setCamera(enable) ?? false,
      DeviceSession.none => false,
    };
  }
}

final deviceActionsProvider = Provider<DeviceActions>(DeviceActions.new);
