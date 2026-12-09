import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/assistant/services/device_capabilities.dart';

void main() {
  group('DeviceCapabilities.fromMeminfo', () {
    test('parses MemTotal and MemAvailable', () {
      const meminfo = '''
MemTotal:       16384000 kB
MemFree:         2048000 kB
MemAvailable:   10240000 kB
Buffers:          512000 kB
''';
      final c = DeviceCapabilities.fromMeminfo(meminfo, diskFreeMb: 5000, abi: 'linux_x86_64');
      expect(c.ramTotalMb, 16384000 ~/ 1024);
      expect(c.ramFreeMb, 10240000 ~/ 1024);
      expect(c.diskFreeMb, 5000);
      expect(c.abi, 'linux_x86_64');
      expect(c.measured, isTrue);
    });

    test('missing fields become null', () {
      const meminfo = 'MemTotal:       8192000 kB\n';
      final c = DeviceCapabilities.fromMeminfo(meminfo);
      expect(c.ramTotalMb, 8192000 ~/ 1024);
      expect(c.ramFreeMb, isNull);
      expect(c.measured, isTrue); // total is present
    });

    test('empty meminfo is not measured', () {
      final c = DeviceCapabilities.fromMeminfo('');
      expect(c.measured, isFalse);
      expect(c.ramTotalMb, isNull);
    });

    test('is64Bit detects 64-bit ABI', () {
      expect(const DeviceCapabilities(abi: 'linux_x86_64').is64Bit, isTrue);
      expect(const DeviceCapabilities(abi: 'android_arm64').is64Bit, isTrue);
      expect(const DeviceCapabilities(abi: 'android_arm').is64Bit, isFalse);
      expect(const DeviceCapabilities(abi: 'unknown').is64Bit, isFalse);
    });
  });

  group('evaluateModel', () {
    const light = ModelOption(id: 'light', name: 'Light', sizeMb: 300, ramRequiredMb: 900);
    const heavy = ModelOption(id: 'heavy', name: 'Heavy', sizeMb: 1100, ramRequiredMb: 3000);

    test('recommended when plenty of RAM and disk', () {
      final c = DeviceCapabilities(ramTotalMb: 8000, ramFreeMb: 6000, diskFreeMb: 5000, abi: 'linux_x86_64');
      expect(evaluateModel(light, c).aptitude, Aptitude.recommended);
    });

    test('does not fit on 32-bit', () {
      final c = DeviceCapabilities(ramTotalMb: 8000, ramFreeMb: 6000, diskFreeMb: 5000, abi: 'android_arm');
      expect(evaluateModel(light, c).aptitude, Aptitude.doesNotFit);
    });

    test('does not fit when disk too small', () {
      final c = DeviceCapabilities(ramTotalMb: 8000, ramFreeMb: 6000, diskFreeMb: 300, abi: 'linux_x86_64');
      expect(evaluateModel(light, c).aptitude, Aptitude.doesNotFit);
    });

    test('does not fit when RAM too low', () {
      final c = DeviceCapabilities(ramTotalMb: 1000, ramFreeMb: 500, diskFreeMb: 5000, abi: 'linux_x86_64');
      expect(evaluateModel(light, c).aptitude, Aptitude.doesNotFit);
    });

    test('heavy when RAM is tight', () {
      final c = DeviceCapabilities(ramTotalMb: 2000, ramFreeMb: 1200, diskFreeMb: 5000, abi: 'linux_x86_64');
      expect(evaluateModel(light, c).aptitude, Aptitude.heavy);
    });

    test('heavy when memory not measured', () {
      final c = DeviceCapabilities(diskFreeMb: 5000, abi: 'linux_x86_64');
      expect(evaluateModel(light, c).aptitude, Aptitude.heavy);
    });

    test('heavy model does not fit on small device', () {
      final c = DeviceCapabilities(ramTotalMb: 2000, ramFreeMb: 1500, diskFreeMb: 5000, abi: 'linux_x86_64');
      expect(evaluateModel(heavy, c).aptitude, Aptitude.doesNotFit);
    });
  });

  group('evaluateAll', () {
    test('returns one evaluation per model', () {
      final c = DeviceCapabilities(ramTotalMb: 8000, ramFreeMb: 6000, diskFreeMb: 5000, abi: 'linux_x86_64');
      expect(evaluateAll(c).length, modelOptions.length);
    });
  });
}
