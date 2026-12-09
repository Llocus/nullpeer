import 'dart:io';

import 'package:nullpeer/core/files/file_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class FakeFolders extends PathProviderPlatform with MockPlatformInterfaceMixin {
  FakeFolders(this.root);

  final String root;

  @override
  Future<String?> getDownloadsPath() async => '$root/Downloads';

  @override
  Future<String?> getApplicationDocumentsPath() async => '$root/Documents';
}

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('folders');
    PathProviderPlatform.instance = FakeFolders(root.path);
    chosenMediaFolder = '';
  });

  tearDown(() async {
    chosenMediaFolder = '';
    await root.delete(recursive: true);
  });

  test('by default saved media go to Downloads/NullPeer', () async {
    final path = await prepareDownloadPath('photo.jpg');
    expect(path, '${root.path}/Downloads/NullPeer/photo.jpg');
  });

  test('a chosen folder is used while it exists, and the default comes back when it is gone', () async {
    final chosen = await Directory('${root.path}/Pictures/Ghost').create(recursive: true);
    chosenMediaFolder = chosen.path;
    expect(await prepareDownloadPath('clip.mp4'), '${chosen.path}/clip.mp4');
    await saveFile('clip.mp4', [1, 2, 3]);
    expect(await prepareDownloadPath('clip.mp4'), '${chosen.path}/clip (1).mp4');
    await chosen.delete(recursive: true);
    expect(await mediaFolderPath(), '${root.path}/Downloads/NullPeer');
  });
}
