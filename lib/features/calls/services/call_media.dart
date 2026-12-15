import 'package:flutter/widgets.dart';

import '../../../core/realtime/peer_link.dart';

enum CallLinkState { connected, failed }

typedef AudioLevels = ({double incoming, double outgoing});

class CallMediaException implements Exception {
  const CallMediaException(this.device);

  final String device;
}

abstract interface class CallMedia {
  bool get canShareScreen;
  Future<CallLink> open(IceConfig ice, {required bool video});
  Future<LocalMedia> local({required bool video});
}

abstract interface class LocalMedia {
  Stream<void> get screenEnded;
  Future<PeerMedia> connect(IceConfig ice);
  Future<void> setMicrophone(bool enabled);
  Future<bool> setCamera(bool enabled);
  Future<bool> setScreen(bool enabled);
  void setDeafened(bool deafened);
  Widget view();
  Future<void> close();
}

abstract interface class PeerMedia {
  Stream<CallLinkState> get states;
  Future<String> offer();
  Future<String> answer(String offer);
  Future<void> complete(String answer);
  Future<void> setVolume(double volume);
  Future<void> setStreamVolume(double volume);
  Future<AudioLevels> audioLevels();
  Widget view({required bool contain});
  Future<void> close();
}

abstract interface class CallLink {
  Stream<CallLinkState> get states;
  Stream<void> get screenEnded;
  Future<String> offer();
  Future<String> answer(String offer);
  Future<void> complete(String answer);
  Future<void> setMicrophone(bool enabled);
  Future<bool> setCamera(bool enabled);
  Future<bool> setScreen(bool enabled);
  void setDeafened(bool deafened);
  Future<void> setVolume(double volume);
  Future<void> setStreamVolume(double volume);
  Widget localView();
  Widget remoteView({required bool contain});
  Future<void> close();
}
