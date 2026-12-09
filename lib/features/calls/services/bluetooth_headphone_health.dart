import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

class AudioCard {
  final String name;
  final String? activeProfile;
  final String description;
  const AudioCard(this.name, this.activeProfile, this.description);

  bool get isBluetooth => name.startsWith('bluez_card.');

  String? get address => isBluetooth ? name.substring('bluez_card.'.length).replaceAll('_', ':') : null;

  bool get inCallMode => isCallProfile(activeProfile);
}

bool isCallProfile(String? profile) =>
    profile != null && (profile.startsWith('headset-head-unit') || profile == 'handsfree_head_unit' || profile == 'bap-duplex');

List<AudioCard> parseAudioCards(String output) {
  final cards = <AudioCard>[];
  for (final block in output.split(RegExp(r'^Card #\d+\s*$', multiLine: true)).skip(1)) {
    final name = RegExp(r'^\s*Name:\s*(\S+)', multiLine: true).firstMatch(block)?.group(1);
    if (name == null) continue;
    final profile = RegExp(r'^\s*Active Profile:\s*(\S+)', multiLine: true).firstMatch(block)?.group(1);
    final description = RegExp(r'device\.description\s*=\s*"([^"]*)"').firstMatch(block)?.group(1) ?? '';
    cards.add(AudioCard(name, profile, description));
  }
  return cards;
}

class StuckHeadphone {
  final String name;
  final String address;
  const StuckHeadphone(this.name, this.address);
}

typedef CommandRunner = Future<ProcessResult> Function(String program, List<String> arguments);

Future<ProcessResult> _runCommand(String program, List<String> arguments) =>
    Process.run(program, arguments, environment: const {'LC_ALL': 'C'}).timeout(const Duration(seconds: 8));

class BluetoothHeadphoneHealth {
  static final BluetoothHeadphoneHealth instance = BluetoothHeadphoneHealth._(
    enabled: !kIsWeb && Platform.isLinux,
    run: _runCommand,
    systemWait: const Duration(milliseconds: 3000),
    repairWait: const Duration(milliseconds: 1500),
  );

  BluetoothHeadphoneHealth.forTest({required CommandRunner run, Duration systemWait = Duration.zero, Duration repairWait = Duration.zero, bool enabled = true})
    : this._(enabled: enabled, run: run, systemWait: systemWait, repairWait: repairWait);

  BluetoothHeadphoneHealth._({required this.enabled, required this.run, required this.systemWait, required this.repairWait});

  final bool enabled;
  final CommandRunner run;
  final Duration systemWait;
  final Duration repairWait;

  final ValueNotifier<StuckHeadphone?> stuckHeadphone = ValueNotifier<StuckHeadphone?>(null);

  final Map<String, String?> _previousProfiles = {};
  int _openCaptures = 0;

  Future<List<AudioCard>> cards() async {
    try {
      final r = await run('pactl', const ['list', 'cards']);
      return r.exitCode == 0 ? parseAudioCards('${r.stdout}') : const [];
    } catch (_) {
      return const [];
    }
  }

  Future<List<String>> bluetoothHeadphoneDescriptions() async => [
    for (final c in await cards())
      if (c.isBluetooth && c.description.isNotEmpty) c.description,
  ];

  Future<void> beforeCapture() async {
    if (!enabled) return;
    if (_openCaptures++ > 0) return;
    for (final c in await cards()) {
      if (!c.isBluetooth) continue;
      final previous = _previousProfiles[c.name];
      if (c.inCallMode && previous != null && !isCallProfile(previous)) {
        continue;
      }
      _previousProfiles[c.name] = c.activeProfile;
    }
  }

  Future<void> afterCapture() async {
    if (!enabled) return;
    if (_openCaptures > 0) _openCaptures--;
    if (_openCaptures > 0) return;
    if (_previousProfiles.isEmpty) return;
    if (systemWait > Duration.zero) {
      await Future<void>.delayed(systemWait);
    }
    if (_openCaptures > 0) return;
    try {
      await _recover();
    } catch (_) {}
  }

  bool _isStuck(AudioCard c) => c.inCallMode && _previousProfiles.containsKey(c.name) && !isCallProfile(_previousProfiles[c.name]);

  Future<void> _recover() async {
    final stuck = [
      for (final c in await cards())
        if (_isStuck(c)) c,
    ];
    if (stuck.isEmpty) {
      stuckHeadphone.value = null;
      return;
    }
    for (final c in stuck) {
      final before = _previousProfiles[c.name];
      if (before == null || before.isEmpty || before == 'off') continue;
      try {
        await run('pactl', ['set-card-profile', c.name, before]);
      } catch (_) {}
    }
    if (repairWait > Duration.zero) {
      await Future<void>.delayed(repairWait);
    }
    final still = [
      for (final c in await cards())
        if (_isStuck(c)) c,
    ];
    if (still.isEmpty) {
      stuckHeadphone.value = null;
    } else {
      final c = still.first;
      stuckHeadphone.value = StuckHeadphone(c.description.isEmpty ? 'Bluetooth headphone' : c.description, c.address ?? '');
    }
  }

  Future<bool> reconnect(StuckHeadphone headphone) async {
    if (headphone.address.isEmpty || !RegExp(r'^[0-9A-Fa-f:]{17}$').hasMatch(headphone.address)) {
      return false;
    }
    try {
      await run('bluetoothctl', ['disconnect', headphone.address]);
      await Future<void>.delayed(repairWait * 3);
      final r = await run('bluetoothctl', ['connect', headphone.address]);
      final ok = '${r.stdout}'.contains('Connection successful');
      if (ok) stuckHeadphone.value = null;
      return ok;
    } catch (_) {
      return false;
    }
  }
}
