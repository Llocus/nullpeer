import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/models/presence.dart';
import '../../chat/providers/chat_providers.dart';
import '../../lock/lock_screen.dart';
import '../models/call.dart';
import '../services/call_media.dart';
import '../services/call_service.dart';
import '../services/peer_volumes.dart';
import '../services/system_call_alert.dart';
import 'device_controls.dart';
import '../../home/home_navigation.dart';

class Ringtone {
  AudioPlayer? _player;
  bool _playing = false;

  Future<void> start() async {
    if (_playing) return;
    _playing = true;
    try {
      var player = _player;
      if (player == null) {
        player = _player = AudioPlayer();
        await player.setReleaseMode(ReleaseMode.loop);
      }
      if (_playing) await player.play(AssetSource('sounds/call_ringtone.mp3'), volume: 0.8);
    } on Exception {
      _playing = false;
    }
  }

  Future<void> stop() async {
    if (!_playing) return;
    _playing = false;
    try {
      await _player?.stop();
    } on Exception {
      return;
    }
  }

  Future<void> dispose() async {
    _playing = false;
    final player = _player;
    _player = null;
    await player?.dispose();
  }
}

class CallController extends Notifier<Call?> {
  CallService? _service;
  StreamSubscription<Call?>? _changes;
  StreamSubscription<CallEnded>? _endings;
  final _ended = StreamController<CallEnded>.broadcast();
  final _ringtone = Ringtone();

  static const _notificationKey = 'nullpeer.call';

  Stream<CallEnded> get ended => _ended.stream;
  CallService? get service => _service;
  PeerVolumes? get volumes => _service?.volumes;
  CallMediaException? get lastMediaError => _service?.lastMediaError;

  @override
  Call? build() {
    final chat = ref.watch(chatControllerProvider.notifier);
    final services = chat.callServices.listen((service) {
      _bind(service);
      state = service?.call;
    });
    final lock = ref.read(appLockProvider)..keepUnlocked = () => state != null;
    final systemActions = ref.read(systemCallAlertProvider).actions.listen(_onSystemAction);
    ref.onDispose(() {
      systemActions.cancel();
      services.cancel();
      _changes?.cancel();
      _endings?.cancel();
      unawaited(_ringtone.dispose());
      lock.keepUnlocked = null;
    });
    _bind(chat.callService);
    return chat.callService?.call;
  }

  void _bind(CallService? service) {
    if (identical(service, _service)) return;
    _changes?.cancel();
    _endings?.cancel();
    _service = service;
    _changes = service?.changes.listen(_onChange);
    _endings = service?.ended.listen((ended) {
      if (!_ended.isClosed) _ended.add(ended);
    });
  }

  void _onChange(Call? call) {
    final previous = state;
    state = call;
    final ringing = call?.ringing ?? false;
    if (ringing && !(previous?.ringing ?? false)) {
      unawaited(_announce(call!));
    } else if (!ringing && (previous?.ringing ?? false)) {
      unawaited(_ringtone.stop());
      unawaited(ref.read(notifierProvider).cancel(_notificationKey));
      unawaited(ref.read(systemCallAlertProvider).cancel());
    }
    if (call == null) unawaited(_ringtone.stop());
    final live = call?.live ?? false;
    if (live && !(previous?.live ?? false)) {
      unawaited(ref.read(systemCallAlertProvider).ongoing(ref.read(contactProvider(call!.peerId))?.name ?? 'NullPeer'));
    } else if (call == null && previous != null && previous.live) {
      unawaited(ref.read(systemCallAlertProvider).ended());
    }
  }

  void _onSystemAction(CallAlertAction action) {
    final call = state;
    if (call == null || !call.ringing || call.id != action.key) return;
    if (action.accept) {
      ref.read(chatNavigationProvider.notifier).open(call.peerId);
      unawaited(accept());
    } else {
      unawaited(decline());
    }
  }

  Future<void> _announce(Call call) async {
    final userId = ref.read(authControllerProvider).session?.userId ?? '';
    final preferences = ref.read(appPreferencesProvider);
    final busy = preferences.quietWhenBusy(userId) && ref.read(chatControllerProvider).ownPresence == PresenceStatus.busy;
    final contact = ref.read(contactProvider(call.peerId));
    final name = contact?.name ?? tx(en: 'Friend', pt: 'Amigo', es: 'Amigo');
    final rings = preferences.callRingtone(userId) && !busy;
    if (rings && preferences.notifications(userId) && SystemCallAlert.supported) {
      if (await ref
          .read(systemCallAlertProvider)
          .show(key: call.id, name: name, subtitle: incomingLabel(call.kind), video: call.kind == CallKind.video, photo: contact?.photo)) {
        return;
      }
    }
    if (rings) unawaited(_ringtone.start());
    if (!preferences.notifications(userId)) return;
    unawaited(ref.read(notifierProvider).show(_notificationKey, title: name, body: incomingLabel(call.kind), sound: false));
  }

  Future<bool> start(String peerId, CallKind kind) async => await _service?.start(peerId, kind) ?? false;

  Future<bool> accept() async {
    await _ringtone.stop();
    return await _service?.accept() ?? false;
  }

  Future<void> decline() async {
    await _ringtone.stop();
    await _service?.decline();
  }

  Future<void> hangUp() async => _service?.hangUp();

  void minimize(bool value) => _service?.minimize(value);

  Future<void> toggleMicrophone() async {
    if (state?.live ?? false) await ref.read(deviceActionsProvider).toggleMicrophone();
  }

  Future<void> toggleDeafened() async {
    if (state?.live ?? false) await ref.read(deviceActionsProvider).toggleDeafened();
  }

  Future<bool> toggleCamera() async {
    final call = state;
    if (call == null) return false;
    return await _service?.setCamera(call.cameraOff) ?? false;
  }

  Future<bool> toggleScreen() async {
    final call = state;
    if (call == null) return false;
    return await _service?.setScreenSharing(!call.screenSharing) ?? false;
  }

  bool get canShareScreen => _service?.canShareScreen ?? false;
}

final callControllerProvider = NotifierProvider<CallController, Call?>(CallController.new);

String incomingLabel(CallKind kind) => kind == CallKind.video
    ? tx(en: 'Video call received', pt: 'Chamada de vídeo recebida', es: 'Videollamada recibida')
    : tx(en: 'Voice call received', pt: 'Chamada de voz recebida', es: 'Llamada de voz recibida');

String endedMessage(CallEndReason reason, {bool outgoing = true}) => switch (reason) {
  CallEndReason.busy || CallEndReason.declined || CallEndReason.noAnswer when !outgoing => '',
  CallEndReason.busy => tx(en: 'They are on another call.', pt: 'A pessoa está em outra chamada.', es: 'Está en otra llamada.'),
  CallEndReason.declined => tx(en: 'Call declined.', pt: 'Chamada recusada.', es: 'Llamada rechazada.'),
  CallEndReason.noAnswer => tx(en: 'No answer.', pt: 'Ninguém atendeu.', es: 'Nadie contestó.'),
  CallEndReason.failed => tx(en: 'The call connection was lost.', pt: 'A conexão da chamada caiu.', es: 'Se perdió la conexión de la llamada.'),
  CallEndReason.unavailable => tx(
    en: 'Could not use the microphone or reach the other side.',
    pt: 'Não foi possível usar o microfone ou alcançar o outro lado.',
    es: 'No se pudo usar el micrófono o alcanzar al otro lado.',
  ),
  _ => '',
};

final systemCallAlertProvider = Provider<SystemCallAlert>((ref) => SystemCallAlert());
