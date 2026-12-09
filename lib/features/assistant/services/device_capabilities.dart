library;

import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

class DeviceCapabilities {
  final int? ramTotalMb;
  final int? ramFreeMb;

  final int? diskFreeMb;

  final String abi;

  const DeviceCapabilities({this.ramTotalMb, this.ramFreeMb, this.diskFreeMb, this.abi = 'unknown'});

  factory DeviceCapabilities.fromMeminfo(String meminfo, {int? diskFreeMb, String abi = 'unknown'}) {
    int? kb(String field) {
      final m = RegExp('^$field:\\s+(\\d+)\\s*kB', multiLine: true).firstMatch(meminfo);
      return m == null ? null : int.tryParse(m.group(1)!);
    }

    final total = kb('MemTotal'), free = kb('MemAvailable');
    return DeviceCapabilities(
      ramTotalMb: total == null ? null : total ~/ 1024,
      ramFreeMb: free == null ? null : free ~/ 1024,
      diskFreeMb: diskFreeMb,
      abi: abi,
    );
  }

  static Future<DeviceCapabilities> measure({String? path}) async {
    if (kIsWeb) return const DeviceCapabilities();
    String abi = 'unknown';
    try {
      abi = '${Platform.operatingSystem}_${_arch()}';
    } catch (_) {}
    String mem = '';
    try {
      mem = await File('/proc/meminfo').readAsString();
    } catch (_) {}
    int? disk;
    try {
      final r = await Process.run('df', ['-k', path ?? Directory.systemTemp.path]).timeout(const Duration(seconds: 3));
      final lines = r.stdout.toString().trim().split('\n');
      if (lines.length >= 2) {
        final parts = lines.last.trim().split(RegExp(r'\s+'));
        final freeKb = int.tryParse(parts.length > 3 ? parts[3] : '');
        if (freeKb != null) disk = freeKb ~/ 1024;
      }
    } catch (_) {}
    return DeviceCapabilities.fromMeminfo(mem, diskFreeMb: disk, abi: abi);
  }

  static String _arch() {
    try {
      final r = Process.runSync('uname', ['-m']);
      return r.stdout.toString().trim();
    } catch (_) {
      return 'unknown';
    }
  }

  bool get measured => ramTotalMb != null;

  bool get is64Bit => abi.contains('64');
}

enum Aptitude { recommended, heavy, doesNotFit }

class ModelOption {
  final String id;
  final String name;
  final int sizeMb;

  final int ramRequiredMb;

  final bool available;

  const ModelOption({required this.id, required this.name, required this.sizeMb, required this.ramRequiredMb, this.available = false});
}

const List<ModelOption> modelOptions = [
  ModelOption(id: 'smollm2_360m', name: 'SmolLM2 360M (very light)', sizeMb: 270, ramRequiredMb: 900),
  ModelOption(id: 'qwen25_05b', name: 'Qwen2.5 0.5B (light)', sizeMb: 400, ramRequiredMb: 1300),
  ModelOption(id: 'qwen25_15b', name: 'Qwen2.5 1.5B (better, heavier)', sizeMb: 1100, ramRequiredMb: 3000),
];

class ModelEvaluation {
  final ModelOption model;
  final Aptitude aptitude;
  final String reason;
  const ModelEvaluation(this.model, this.aptitude, this.reason);
}

ModelEvaluation evaluateModel(ModelOption m, DeviceCapabilities c) {
  if (!c.is64Bit && c.abi != 'unknown') {
    return ModelEvaluation(m, Aptitude.doesNotFit, 'the processor on this device is 32-bit');
  }
  final disk = c.diskFreeMb;
  if (disk != null && disk < m.sizeMb * 1.3) {
    return ModelEvaluation(m, Aptitude.doesNotFit, 'not enough space: needs ${(m.sizeMb * 1.3).round()} MB free, has $disk MB');
  }
  final free = c.ramFreeMb, total = c.ramTotalMb;
  if (free == null || total == null) {
    return ModelEvaluation(m, Aptitude.heavy, 'could not measure memory; may be slow');
  }
  if (free < m.ramRequiredMb * 0.6 || total < m.ramRequiredMb) {
    return ModelEvaluation(m, Aptitude.doesNotFit, 'low memory: needs about ${m.ramRequiredMb} MB free, has $free MB');
  }
  if (free < m.ramRequiredMb * 1.5) {
    return ModelEvaluation(m, Aptitude.heavy, 'fits but tight ($free MB free): may be slow and use more battery');
  }
  return ModelEvaluation(m, Aptitude.recommended, 'fits comfortably ($free MB free)');
}

List<ModelEvaluation> evaluateAll(DeviceCapabilities c) => [for (final m in modelOptions) evaluateModel(m, c)];
