import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/models/presence.dart';
import '../../chat/providers/chat_providers.dart';
import '../models/call.dart';
import '../models/group_call.dart';
import '../services/call_media.dart';
import '../services/group_call_service.dart';
import 'call_providers.dart';
import 'device_controls.dart';
import '../services/system_call_alert.dart';
import '../../home/home_navigation.dart';

class GroupCallController extends Notifier<GroupCall?> {
  GroupCallService? _service;
  StreamSubscription<GroupCall?>? _changes;
  final _ringtone = Ringtone();

  static const _notificationKey = 'nullpeer.group_call';

  GroupCallService? get service => _service;

  @override
  GroupCall? build() {
    final chat = ref.watch(chatControllerProvider.notifier);
    final services = chat.groupCallServices.listen((service) {
      _bind(service);
      state = service?.call;
    });
    final systemActions = ref.read(systemCallAlertProvider).actions.listen(_onSystemAction);
    ref.onDispose(() {
      systemActions.cancel();
      services.cancel();
      _changes?.cancel();
      unawaited(_ringtone.dispose());
    });
    _bind(chat.groupCallService);
    return chat.groupCallService?.call;
  }

  void _bind(GroupCallService? service) {
    if (identical(service, _service)) return;
    _changes?.cancel();
    _service = service;
    _changes = service?.changes.listen(_onChange);
  }

  void _onChange(GroupCall? call) {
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
    final joined = call?.joined ?? false;
    if (joined && !(previous?.joined ?? false)) {
      unawaited(ref.read(systemCallAlertProvider).ongoing(ref.read(chatControllerProvider).groups[call!.groupId]?.name ?? 'NullPeer'));
    } else if (call == null && previous != null && previous.joined) {
      unawaited(ref.read(systemCallAlertProvider).ended());
    }
  }

  void _onSystemAction(CallAlertAction action) {
    final call = state;
    if (call == null || !call.ringing || call.id != action.key) return;
    if (action.accept) {
      ref.read(chatNavigationProvider.notifier).open(call.groupId);
      unawaited(join());
    } else {
      unawaited(decline());
    }
  }

  Future<void> _announce(GroupCall call) async {
    final userId = ref.read(authControllerProvider).session?.userId ?? '';
    final preferences = ref.read(appPreferencesProvider);
    final busy = preferences.quietWhenBusy(userId) && ref.read(chatControllerProvider).ownPresence == PresenceStatus.busy;
    final group = ref.read(chatControllerProvider).groups[call.groupId];
    final name = group?.name ?? tx(en: 'Group', pt: 'Grupo', es: 'Grupo');
    final rings = preferences.callRingtone(userId) && !busy;
    if (rings && preferences.notifications(userId) && SystemCallAlert.supported) {
      if (await ref
          .read(systemCallAlertProvider)
          .show(key: call.id, name: name, subtitle: groupIncomingLabel(call.kind), video: call.kind == CallKind.video, photo: group?.photoBytes)) {
        return;
      }
    }
    if (rings) unawaited(_ringtone.start());
    if (!preferences.notifications(userId)) return;
    unawaited(ref.read(notifierProvider).show(_notificationKey, title: name, body: groupIncomingLabel(call.kind), sound: false));
  }

  CallMediaException? get lastMediaError => _service?.lastMediaError;

  Future<bool> start(String groupId, CallKind kind) async => await _service?.start(groupId, kind) ?? false;

  Future<bool> join({String? groupId}) async {
    await _ringtone.stop();
    return await _service?.join(groupId: groupId) ?? false;
  }

  Future<void> decline() async {
    await _ringtone.stop();
    await _service?.decline();
  }

  Future<void> leave() async => _service?.leave();

  Future<void> toggleMicrophone() async {
    if (state?.joined ?? false) await ref.read(deviceActionsProvider).toggleMicrophone();
  }

  Future<void> toggleDeafened() async {
    if (state?.joined ?? false) await ref.read(deviceActionsProvider).toggleDeafened();
  }

  Future<bool> toggleCamera() async {
    final call = state;
    return call != null && (await _service?.setCamera(call.cameraOff) ?? false);
  }

  Future<bool> toggleScreen() async {
    final call = state;
    return call != null && (await _service?.setScreenSharing(!call.screenSharing) ?? false);
  }
}

String groupIncomingLabel(CallKind kind) => kind == CallKind.video
    ? tx(en: 'Group video call', pt: 'Videochamada em grupo', es: 'Videollamada grupal')
    : tx(en: 'Group voice call', pt: 'Chamada de voz em grupo', es: 'Llamada de voz grupal');

final groupCallControllerProvider = NotifierProvider<GroupCallController, GroupCall?>(GroupCallController.new);

class GroupRoomsController extends Notifier<Map<String, ActiveRoom>> {
  Timer? _tick;

  @override
  Map<String, ActiveRoom> build() {
    final chat = ref.watch(chatControllerProvider.notifier);
    StreamSubscription<Map<String, ActiveRoom>>? rooms;
    void bind(GroupCallService? service) {
      rooms?.cancel();
      rooms = service?.roomChanges.listen((value) => state = value);
      state = service?.rooms ?? const {};
    }

    final services = chat.groupCallServices.listen(bind);
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => state = chat.groupCallService?.rooms ?? const {});
    ref.onDispose(() {
      services.cancel();
      rooms?.cancel();
      _tick?.cancel();
    });
    rooms = chat.groupCallService?.roomChanges.listen((value) => state = value);
    return chat.groupCallService?.rooms ?? const {};
  }
}

final groupRoomsProvider = NotifierProvider<GroupRoomsController, Map<String, ActiveRoom>>(GroupRoomsController.new);
