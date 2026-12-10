import 'package:package_info_plus/package_info_plus.dart';
import 'package:web/web.dart' as web;

import 'update_models.dart';
import 'update_platform.dart';

class WebUpdatePlatform implements UpdatePlatform {
  @override
  bool get canDownload => false;

  @override
  Future<InstalledVersion> installed() async {
    final info = await PackageInfo.fromPlatform();
    return InstalledVersion(platform: 'web', version: info.version, build: int.tryParse(info.buildNumber) ?? 0, patch: 0, arch: '');
  }

  @override
  Future<int> stored(UpdateOffer offer) async => 0;

  @override
  Future<void> install(UpdateOffer offer, Stream<List<int>> bytes, ProgressCallback onProgress, {int offset = 0}) => restart();

  @override
  Future<InstallMode> installMode(UpdateOffer offer) async => InstallMode.immediate;

  @override
  Future<void> finishInstall() async {}

  @override
  Future<void> restart({bool hidden = false}) async => web.window.location.reload();

  @override
  Future<void> markHealthy() async {}

  @override
  Future<bool> isRejected(Release release) async => false;
}

UpdatePlatform createPlatform() => WebUpdatePlatform();

Future<void> recoverInstalledData() async {}
