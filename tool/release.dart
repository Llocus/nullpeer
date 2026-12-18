import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'release/plan.dart';

const _usage = '''
usage:
  dart run tool/release.dart plan --server URL [--force-full]
  dart run tool/release.dart publish --server URL --dist DIR --mode full|patch --version X.Y.Z --build N --native-build N [--patch N] [--notes TEXT]

publish reads the signing key from NULLPEER_RELEASE_KEY (file) or NULLPEER_RELEASE_KEY_PEM (contents)
and the admin token from NULLPEER_UPDATE_ADMIN_TOKEN.
''';

Future<void> main(List<String> arguments) async {
  if (arguments.isEmpty) _fail(_usage);
  final options = _options(arguments.skip(1).toList());
  switch (arguments.first) {
    case 'plan':
      await _plan(options);
    case 'publish':
      await _publish(options);
    default:
      _fail(_usage);
  }
}

Never _fail(String message) {
  stderr.writeln(message);
  exit(1);
}

Map<String, String> _options(List<String> arguments) {
  final options = <String, String>{};
  for (var index = 0; index < arguments.length; index++) {
    final name = arguments[index];
    if (!name.startsWith('--')) _fail('unexpected argument $name\n$_usage');
    final takesValue = index + 1 < arguments.length && !arguments[index + 1].startsWith('--');
    options[name.substring(2)] = takesValue ? arguments[++index] : 'true';
  }
  return options;
}

String _required(Map<String, String> options, String name) => options[name] ?? _fail('--$name is required\n$_usage');

String _git(List<String> arguments) {
  final result = Process.runSync('git', arguments);
  if (result.exitCode != 0) _fail('git ${arguments.join(' ')}: ${result.stderr}');
  return (result.stdout as String).trim();
}

String _pubspecVersion() {
  final line = File('pubspec.yaml').readAsLinesSync().firstWhere((line) => line.startsWith('version:'), orElse: () => _fail('pubspec.yaml has no version'));
  return line.substring('version:'.length).trim().split('+').first;
}

Future<Map<String, dynamic>?> _latest(String server, {required String platform, required String arch, required String version, required int build}) async {
  final uri = Uri.parse(server)
      .resolve('/api/updates/check')
      .replace(queryParameters: {'platform': platform, 'arch': arch, 'version': version, 'build': '$build', 'patch': '0'});
  final response = await _withRetry(() => http.get(uri));
  if (response.statusCode != 200) _fail('GET $uri: ${response.statusCode} ${response.body}');
  final body = jsonDecode(response.body) as Map<String, dynamic>;
  return body['available'] == true ? body['release'] as Map<String, dynamic> : null;
}

const _targets = [
  ('android', 'arm64-v8a'),
  ('android', 'armeabi-v7a'),
  ('android', 'x86_64'),
  ('linux', 'x86_64'),
  ('windows', 'x86_64'),
  ('macos', ''),
  ('web', ''),
];

List<String> _changedSince(ShippedRelease? release) =>
    release == null ? [] : _git(['diff', '--name-only', '--relative', release.tag, 'HEAD']).split('\n').where((path) => path.isNotEmpty).toList();

Future<void> _plan(Map<String, String> options) async {
  final server = _required(options, 'server');
  final flutter = Platform.environment['FLUTTER_VERSION'] ?? _fail('FLUTTER_VERSION is not set');
  final tags = _git(['tag', '--list', '${ShippedRelease.tagPrefix}*', '--format=%(refname:short)\t%(contents:subject)']);
  final shipped = [
    for (final line in tags.split('\n').where((line) => line.isNotEmpty)) ?ShippedRelease.fromTag(line.split('\t').first, line.split('\t').skip(1).join('\t')),
  ];
  final lastFull = ShippedRelease.latest(shipped, fullOnly: true);
  final lastShipped = ShippedRelease.latest(shipped);
  var publishedBuild = 0;
  var publishedPatch = 0;
  for (final (platform, arch) in _targets) {
    final release = await _latest(server, platform: platform, arch: arch, version: '0.0.0', build: 0);
    if (release != null && release['version'] == _pubspecVersion() && (release['build'] as int) > publishedBuild) publishedBuild = release['build'] as int;
    if (lastFull == null || !(platform == 'android' || platform == 'linux')) continue;
    final patch = await _latest(server, platform: platform, arch: arch, version: lastFull.version, build: lastFull.build);
    if (patch != null && patch['kind'] == 'patch' && patch['build'] == lastFull.build && (patch['patch'] as int) > publishedPatch) {
      publishedPatch = patch['patch'] as int;
    }
  }
  final plan = planRelease(
    version: _pubspecVersion(),
    flutter: flutter,
    lastFull: lastFull,
    lastShipped: lastShipped,
    changedSinceFull: _changedSince(lastFull),
    changedSinceShipped: _changedSince(lastShipped),
    publishedBuild: publishedBuild,
    publishedPatch: publishedPatch,
    forceFull: options['force-full'] == 'true',
  );
  final notes = lastShipped == null
      ? _git(['log', '-1', '--format=%s'])
      : _git(['log', '--no-merges', '--format=%s', '-n', '20', '${lastShipped.tag}..HEAD', '--', '.']);
  stdout.writeln('${plan.mode.name}: ${plan.reason}');
  final outputs = {
    ...plan.outputs,
    'tag': plan.mode == ReleaseMode.none ? '' : ShippedRelease.tagFor(plan.version, plan.build),
    'tag_message': ShippedRelease.messageFor(plan.mode, flutter),
  };
  outputs.forEach((name, value) => stdout.writeln('  $name=$value'));
  final githubOutput = Platform.environment['GITHUB_OUTPUT'];
  if (githubOutput != null) {
    final sink = File(githubOutput).openWrite(mode: FileMode.append);
    outputs.forEach((name, value) => sink.writeln('$name=$value'));
    sink
      ..writeln('notes<<NULLPEER_NOTES')
      ..writeln(notes)
      ..writeln('NULLPEER_NOTES');
    await sink.close();
  }
}

class _Artifact {
  const _Artifact({required this.file, required this.platform, required this.kind, required this.arch, required this.build, this.installer});

  final File file;
  final String platform;
  final String kind;
  final String arch;
  final int build;
  final File? installer;
}

List<_Artifact> _artifacts(Directory dist, {required ReleaseMode mode, required int build, required int nativeBuild}) {
  final artifacts = <_Artifact>[];
  final nativeKind = mode == ReleaseMode.patch ? 'patch' : 'full';
  for (final entity in dist.listSync().whereType<File>()) {
    final name = p.basename(entity.path);
    final android = RegExp(r'^nullpeer-android-(.+)\.(apk|so)$').firstMatch(name);
    if (android != null && (android.group(2) == 'so') == (mode == ReleaseMode.patch)) {
      artifacts.add(_Artifact(file: entity, platform: 'android', kind: nativeKind, arch: android.group(1)!, build: nativeBuild));
    } else if ((name == 'nullpeer-linux-x64.tar.gz' && mode == ReleaseMode.full) || (name == 'nullpeer-linux-x64.so' && mode == ReleaseMode.patch)) {
      artifacts.add(_Artifact(file: entity, platform: 'linux', kind: nativeKind, arch: 'x86_64', build: nativeBuild));
    } else if (name == 'nullpeer-windows-x64.zip') {
      final setup = File(p.join(dist.path, 'nullpeer-windows-x64-setup.exe'));
      artifacts.add(_Artifact(file: entity, platform: 'windows', kind: 'full', arch: 'x86_64', build: build, installer: setup.existsSync() ? setup : null));
    } else if (name == 'nullpeer-macos.zip') {
      artifacts.add(_Artifact(file: entity, platform: 'macos', kind: 'full', arch: '', build: build));
    } else if (name == 'nullpeer-web.zip') {
      artifacts.add(_Artifact(file: entity, platform: 'web', kind: 'full', arch: '', build: build));
    }
  }
  artifacts.sort((a, b) => '${a.platform}${a.arch}'.compareTo('${b.platform}${b.arch}'));
  return artifacts;
}

Future<SimpleKeyPair> _signingKey() async {
  final path = Platform.environment['NULLPEER_RELEASE_KEY'];
  final text = path != null && path.isNotEmpty
      ? File(path).readAsStringSync()
      : Platform.environment['NULLPEER_RELEASE_KEY_PEM'] ?? _fail('set NULLPEER_RELEASE_KEY or NULLPEER_RELEASE_KEY_PEM');
  final body = text.replaceAll(RegExp(r'-----[^-]+-----'), '').replaceAll(RegExp(r'\s'), '');
  final bytes = base64.decode(body);
  final seed = bytes.length == 32 ? bytes : bytes.sublist(bytes.length - 32);
  if (bytes.length != 32 && !(bytes.length == 48 && bytes[bytes.length - 34] == 0x04 && bytes[bytes.length - 33] == 0x20)) {
    _fail('the signing key is not an Ed25519 key');
  }
  return Ed25519().newKeyPairFromSeed(seed);
}

String _artifactName(String platform, String version, int build, int patch, String arch, String extension) =>
    'nullpeer-$platform-$version+$build${patch > 0 ? '-patch$patch' : ''}${arch.isEmpty ? '' : '-$arch'}$extension';

String _extension(String name) => name.endsWith('.tar.gz') ? '.tar.gz' : p.extension(name);

Future<String> _sha256(File file) async => (await crypto.sha256.bind(file.openRead()).first).toString();

Future<http.Response> _withRetry(Future<http.Response> Function() send) async {
  for (var attempt = 1; ; attempt++) {
    final response = await send();
    if (response.statusCode != 429 || attempt == 30) return response;
    await Future<void>.delayed(const Duration(seconds: 2));
  }
}

Future<void> _upload(String server, String token, String platform, String name, File file) async {
  final uri = Uri.parse(server).resolve('/api/updates/admin/artifacts/${Uri.encodeComponent(platform)}/${Uri.encodeComponent(name)}');
  final response = await _withRetry(() async {
    final request = http.StreamedRequest('PUT', uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Content-Type'] = 'application/octet-stream'
      ..contentLength = await file.length();
    final sending = request.send();
    await file.openRead().forEach(request.sink.add);
    await request.sink.close();
    return http.Response.fromStream(await sending);
  });
  if (response.statusCode != 200) _fail('PUT $uri: ${response.statusCode} ${response.body}');
  final uploaded = (jsonDecode(response.body) as Map<String, dynamic>)['sha256'];
  if (uploaded != await _sha256(file)) _fail('$name arrived with a different SHA-256');
}

Future<void> _publish(Map<String, String> options) async {
  final server = _required(options, 'server');
  final mode = ReleaseMode.values.byName(_required(options, 'mode'));
  if (mode == ReleaseMode.none) return;
  final version = _required(options, 'version');
  final build = int.parse(_required(options, 'build'));
  final nativeBuild = int.parse(_required(options, 'native-build'));
  final patch = int.parse(options['patch'] ?? '0');
  final notes = options['notes'] ?? '';
  final token = (Platform.environment['NULLPEER_UPDATE_ADMIN_TOKEN'] ?? '').trim();
  if (token.isEmpty) _fail('NULLPEER_UPDATE_ADMIN_TOKEN is not set');
  final key = await _signingKey();
  final signer = Ed25519();
  final artifacts = _artifacts(Directory(_required(options, 'dist')), mode: mode, build: build, nativeBuild: nativeBuild);
  if (artifacts.isEmpty) _fail('no artifacts to publish');
  for (final artifact in artifacts) {
    final releasePatch = artifact.kind == 'patch' ? patch : 0;
    final fileName = _artifactName(artifact.platform, version, artifact.build, releasePatch, artifact.arch, _extension(artifact.file.path));
    final digest = await _sha256(artifact.file);
    final message = 'nullpeer-release-v1|${artifact.platform}|${artifact.kind}|$version|${artifact.build}|$releasePatch|${artifact.arch}|$digest';
    final release = <String, Object>{
      'platform': artifact.platform,
      'kind': artifact.kind,
      'version': version,
      'build': artifact.build,
      'patch': releasePatch,
      'arch': artifact.arch,
      'mandatory': false,
      'min_version': '',
      'title': 'NullPeer $version',
      'changelog': notes,
      'file_name': fileName,
      'sha256': digest,
      'signature': base64.encode((await signer.sign(utf8.encode(message), keyPair: key)).bytes),
      'store_url': '',
      if (artifact.kind == 'full') 'legacy_signature': base64.encode((await signer.sign(utf8.encode(digest), keyPair: key)).bytes),
      if (artifact.installer != null) 'installer_file_name': '${p.basenameWithoutExtension(fileName)}-setup.exe',
    };
    await _upload(server, token, artifact.platform, fileName, artifact.file);
    if (artifact.installer != null) await _upload(server, token, artifact.platform, release['installer_file_name']! as String, artifact.installer!);
    final uri = Uri.parse(server).resolve('/api/updates/admin/releases');
    final response = await _withRetry(
      () => http.post(uri, headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'}, body: jsonEncode(release)),
    );
    if (response.statusCode != 200) _fail('POST $uri: ${response.statusCode} ${response.body}');
    stdout.writeln(
      'published ${artifact.platform} ${artifact.kind} $version+${artifact.build}${releasePatch > 0 ? ' patch $releasePatch' : ''} ${artifact.arch} $fileName',
    );
  }
}
