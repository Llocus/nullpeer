class AppConfig {
  const AppConfig({required this.baseUrl, required this.releasePublicKey, this.buildTag = ''});

  final String baseUrl;
  final String releasePublicKey;
  final String buildTag;

  Uri get webSocketUri {
    final base = Uri.parse(baseUrl);
    return base.replace(scheme: base.scheme == 'https' ? 'wss' : 'ws', path: '/ws');
  }

  Uri resolve(String path) => Uri.parse(baseUrl).resolve(path);
}

const _serverUrl = String.fromEnvironment('SERVER_URL', defaultValue: 'https://nullpeer.com');
const _releasePublicKey = String.fromEnvironment('RELEASE_PUBLIC_KEY', defaultValue: 'UZf4aHl4nZNUaQ/kfJHt/XSc1k9CL2LEjVM5lNfi7AA=');

const AppConfig appConfig = AppConfig(baseUrl: _serverUrl, releasePublicKey: _releasePublicKey, buildTag: String.fromEnvironment('BUILD_TAG'));
