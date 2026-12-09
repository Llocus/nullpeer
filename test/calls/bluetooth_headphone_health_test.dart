import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/calls/services/bluetooth_headphone_health.dart';

void main() {
  group('parseAudioCards', () {
    test('parses pactl list cards output', () {
      const output = '''
Card #0
	Name: alsa_output.pci-0000_02_00.0.analog-stereo
	Driver: alsa
	Profiles:
		output:analog-stereo: Analog stereo output
	Active Profile: output:analog-stereo
	Devices: alsa_output.pci-0000_02_00.0.analog-stereo

Card #1
	Name: bluez_card.A4_40_3E_0E_51_75
	Driver: pulse
	Profiles:
		headset-head-unit: Headset (HSP/HFP)
		a2dp-sink: High Fidelity Playback (A2DP Sink)
	Active Profile: a2dp-sink
	Devices: bluez_card.A4_40_3E_0E_51_75
		Properties:
			device.description = "Baseus Bass BH1 NC"
''';
      final cards = parseAudioCards(output);
      expect(cards, hasLength(2));
      expect(cards[0].name, 'alsa_output.pci-0000_02_00.0.analog-stereo');
      expect(cards[0].isBluetooth, isFalse);
      expect(cards[1].name, 'bluez_card.A4_40_3E_0E_51_75');
      expect(cards[1].isBluetooth, isTrue);
      expect(cards[1].address, 'A4:40:3E:0E:51:75');
      expect(cards[1].inCallMode, isFalse);
      expect(cards[1].description, 'Baseus Bass BH1 NC');
    });
  });

  group('isCallProfile', () {
    test('detects call profiles', () {
      expect(isCallProfile('headset-head-unit'), isTrue);
      expect(isCallProfile('handsfree_head_unit'), isTrue);
      expect(isCallProfile('bap-duplex'), isTrue);
      expect(isCallProfile('a2dp-sink'), isFalse);
      expect(isCallProfile(null), isFalse);
    });
  });

  group('BluetoothHeadphoneHealth', () {
    test('beforeCapture saves previous profiles', () async {
      final health = BluetoothHeadphoneHealth.forTest(run: (program, args) async => ProcessResult(0, 0, '', ''));
      await health.beforeCapture();
      expect(health.stuckHeadphone.value, isNull);
    });

    test('afterCapture recovers stuck headphone', () async {
      final health = BluetoothHeadphoneHealth.forTest(run: (program, args) async => ProcessResult(0, 0, '', ''));
      await health.beforeCapture();
      await health.afterCapture();
      expect(health.stuckHeadphone.value, isNull);
    });

    test('disabled health does nothing', () async {
      final health = BluetoothHeadphoneHealth.forTest(run: (program, args) async => ProcessResult(0, 0, '', ''), enabled: false);
      await health.beforeCapture();
      await health.afterCapture();
      expect(health.stuckHeadphone.value, isNull);
    });
  });
}
