import 'update_models.dart';
import 'update_platform_io.dart' if (dart.library.js_interop) 'update_platform_web.dart' as implementation;

typedef ProgressCallback = void Function(int received, int total);

enum InstallMode { immediate, whenIdle, confirm }

abstract interface class UpdatePlatform {
  Future<InstalledVersion> installed();

  bool get canDownload;

  Future<int> stored(UpdateOffer offer);

  Future<void> install(UpdateOffer offer, Stream<List<int>> bytes, ProgressCallback onProgress, {int offset = 0});

  Future<InstallMode> installMode(UpdateOffer offer);

  Future<void> finishInstall();

  Future<void> restart({bool hidden = false});

  Future<void> markHealthy();

  Future<bool> isRejected(Release release);
}

UpdatePlatform createUpdatePlatform() => implementation.createPlatform();

Future<void> recoverInstalledData() => implementation.recoverInstalledData();
