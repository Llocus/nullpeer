import 'dart:convert';

import 'package:cryptography/cryptography.dart';

enum ReleaseKind { full, patch }

class Release {
  const Release({
    required this.platform,
    required this.kind,
    required this.version,
    required this.build,
    required this.patch,
    required this.arch,
    required this.title,
    required this.changelog,
    required this.fileName,
    required this.size,
    required this.sha256,
    required this.signature,
    required this.storeUrl,
  });

  final String platform;
  final ReleaseKind kind;
  final String version;
  final int build;
  final int patch;
  final String arch;
  final String title;
  final String changelog;
  final String fileName;
  final int size;
  final String sha256;
  final String signature;
  final String storeUrl;

  String get label => kind == ReleaseKind.patch ? '$version+$build #$patch' : '$version+$build';

  String get signedMessage => 'nullpeer-release-v1|$platform|${kind.name}|$version|$build|$patch|$arch|$sha256';

  factory Release.fromJson(Map<String, dynamic> json) => Release(
    platform: json['platform'] as String,
    kind: json['kind'] == 'patch' ? ReleaseKind.patch : ReleaseKind.full,
    version: json['version'] as String,
    build: (json['build'] as num).toInt(),
    patch: (json['patch'] as num?)?.toInt() ?? 0,
    arch: json['arch'] as String? ?? '',
    title: json['title'] as String? ?? '',
    changelog: json['changelog'] as String? ?? '',
    fileName: json['file_name'] as String? ?? '',
    size: (json['size'] as num?)?.toInt() ?? 0,
    sha256: json['sha256'] as String? ?? '',
    signature: json['signature'] as String? ?? '',
    storeUrl: json['store_url'] as String? ?? '',
  );

  Future<bool> verify(String publicKey) async {
    try {
      return await Ed25519().verify(
        utf8.encode(signedMessage),
        signature: Signature(base64Decode(signature), publicKey: SimplePublicKey(base64Decode(publicKey), type: KeyPairType.ed25519)),
      );
    } on FormatException {
      return false;
    }
  }
}

class UpdateOffer {
  const UpdateOffer({required this.release, required this.mandatory, required this.downloadPath});

  final Release release;
  final bool mandatory;
  final String downloadPath;

  bool get isPatch => release.kind == ReleaseKind.patch;
}

class InstalledVersion {
  const InstalledVersion({required this.platform, required this.version, required this.build, required this.patch, required this.arch});

  final String platform;
  final String version;
  final int build;
  final int patch;
  final String arch;

  String get label => patch > 0 ? '$version+$build #$patch' : '$version+$build';
}

class UpdateException implements Exception {
  const UpdateException(this.code);

  final String code;

  @override
  String toString() => 'UpdateException($code)';
}
