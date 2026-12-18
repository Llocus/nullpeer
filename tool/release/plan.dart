enum ReleaseMode { none, patch, full }

class ShippedRelease {
  const ShippedRelease({required this.version, required this.build, required this.flutter, required this.full});

  final String version;
  final int build;
  final String flutter;
  final bool full;

  static const tagPrefix = 'release/';

  static String tagFor(String version, int build) => '$tagPrefix$version+$build';

  static String messageFor(ReleaseMode mode, String flutter) => '${mode.name} flutter $flutter';

  String get tag => tagFor(version, build);

  static ShippedRelease? fromTag(String tag, String message) {
    final match = RegExp(r'^release/(\d+\.\d+\.\d+)\+(\d+)$').firstMatch(tag.trim());
    if (match == null) return null;
    final flutter = RegExp(r'flutter (\S+)').firstMatch(message)?.group(1) ?? '';
    return ShippedRelease(version: match.group(1)!, build: int.parse(match.group(2)!), flutter: flutter, full: !message.trimLeft().startsWith('patch'));
  }

  static ShippedRelease? latest(Iterable<ShippedRelease> releases, {bool fullOnly = false}) {
    ShippedRelease? best;
    for (final release in releases) {
      if (fullOnly && !release.full) continue;
      if (best == null || release.build > best.build) best = release;
    }
    return best;
  }
}

class ReleasePlan {
  const ReleasePlan({required this.mode, required this.version, required this.build, required this.nativeBuild, required this.patch, required this.reason});

  final ReleaseMode mode;
  final String version;
  final int build;
  final int nativeBuild;
  final int patch;
  final String reason;

  int get androidBuild => nativeBuild == 0 ? 0 : androidVersionCode(version, nativeBuild);

  Map<String, String> get outputs => {
    'mode': mode.name,
    'version': version,
    'build': '$build',
    'native_build': '$nativeBuild',
    'android_build': '$androidBuild',
    'patch': '$patch',
  };
}

int androidVersionCode(String version, int build) {
  final parts = [...version.split('.').map((part) => int.tryParse(part) ?? 0), 0, 0, 0].take(3).toList();
  return ((parts[0] * 100 + parts[1]) * 100 + parts[2]) * 1000 + build;
}

const _ignoredPrefixes = ['test/', 'integration_test/', 'tool/', '.github/'];
const _ignoredFiles = ['.gitignore', 'analysis_options.yaml', 'LICENSE.md'];

bool ships(String path) => !(path.endsWith('.md') || _ignoredFiles.contains(path) || _ignoredPrefixes.any(path.startsWith));

bool _dartOnly(String path) => path.startsWith('lib/') && path.endsWith('.dart');

String _describe(List<String> paths) => '${paths.first}${paths.length > 1 ? ' and ${paths.length - 1} more' : ''}';

ReleasePlan planRelease({
  required String version,
  required String flutter,
  required ShippedRelease? lastFull,
  required ShippedRelease? lastShipped,
  required List<String> changedSinceFull,
  required List<String> changedSinceShipped,
  required int publishedBuild,
  required int publishedPatch,
  bool forceFull = false,
}) {
  final sameVersion = [
    publishedBuild,
    for (final release in [lastShipped, lastFull])
      if (release != null && release.version == version) release.build,
  ];
  final nextBuild = sameVersion.reduce((a, b) => a > b ? a : b) + 1;
  ReleasePlan full(String reason) => ReleasePlan(mode: ReleaseMode.full, version: version, build: nextBuild, nativeBuild: nextBuild, patch: 0, reason: reason);
  if (forceFull) return full('a full release was requested');
  if (lastFull == null) return full('there is no earlier full release');
  final shipped = lastShipped ?? lastFull;
  if (!changedSinceShipped.any(ships)) {
    return ReleasePlan(
      mode: ReleaseMode.none,
      version: version,
      build: 0,
      nativeBuild: 0,
      patch: 0,
      reason: 'nothing that ships in the app changed since ${shipped.tag}',
    );
  }
  if (lastFull.version != version) return full('the version changed from ${lastFull.version} to $version');
  if (lastFull.flutter != flutter) return full('Flutter changed from ${lastFull.flutter.isEmpty ? 'unknown' : lastFull.flutter} to $flutter');
  final native = changedSinceFull.where(ships).where((path) => !_dartOnly(path)).toList();
  if (native.isNotEmpty) return full('${_describe(native)} changed outside the Dart code since ${lastFull.tag}');
  return ReleasePlan(
    mode: ReleaseMode.patch,
    version: version,
    build: nextBuild,
    nativeBuild: lastFull.build,
    patch: publishedPatch + 1,
    reason: 'only Dart code changed since ${lastFull.tag}',
  );
}
