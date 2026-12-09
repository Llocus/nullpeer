import 'package:http/http.dart' as http;

import '../../core/api_client.dart';
import 'update_models.dart';
import 'update_platform.dart';

class UpdateService {
  UpdateService({required this._api, required this.publicKey, required this.platform, http.Client? client}) : _client = client ?? http.Client();

  final ApiClient _api;
  final String publicKey;
  final UpdatePlatform platform;
  final http.Client _client;

  static const _downloadPrefix = '/api/updates/download/';

  Future<UpdateOffer?> check(InstalledVersion installed) async {
    final response = await _api.getJson(
      '/api/updates/check',
      query: {
        'platform': installed.platform,
        'version': installed.version,
        'build': '${installed.build}',
        'patch': '${installed.patch}',
        'arch': installed.arch,
      },
    );
    if (response['available'] != true) return null;
    final release = Release.fromJson((response['release'] as Map).cast<String, dynamic>());
    final downloadPath = response['download_url'] as String? ?? '';
    final consistent =
        release.platform == installed.platform &&
        (release.kind == ReleaseKind.full || (release.version == installed.version && release.build == installed.build && release.patch > installed.patch)) &&
        (downloadPath.isEmpty || (downloadPath.startsWith(_downloadPrefix) && !downloadPath.contains('..')));
    if (!consistent || !await release.verify(publicKey)) throw const UpdateException('ERR_UPDATE_SIGNATURE');
    return UpdateOffer(release: release, mandatory: response['mandatory'] == true, downloadPath: downloadPath);
  }

  Future<void> install(UpdateOffer offer, ProgressCallback onProgress) async {
    if (offer.downloadPath.isEmpty) {
      await platform.install(offer, const Stream.empty(), onProgress);
      return;
    }
    final size = offer.release.size;
    var offset = await platform.stored(offer);
    if (size > 0 && offset >= size) {
      onProgress(size, size);
      await platform.install(offer, const Stream.empty(), onProgress, offset: size);
      return;
    }
    final request = http.Request('GET', _api.uri(offer.downloadPath));
    if (offset > 0) request.headers['Range'] = 'bytes=$offset-';
    final response = await _client.send(request);
    if (response.statusCode == 200) {
      offset = 0;
    } else if (response.statusCode != 206 || offset == 0 || !(response.headers['content-range'] ?? '').startsWith('bytes $offset-')) {
      await response.stream.drain<void>();
      throw const UpdateException('ERR_UPDATE_DOWNLOAD');
    }
    await platform.install(offer, response.stream, onProgress, offset: offset);
  }
}
