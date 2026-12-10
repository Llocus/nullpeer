import 'dart:typed_data';

bool get soundboardFolderAvailable => false;

Future<List<(String, String)>> listSoundboardFiles() async => const [];

Future<Uint8List?> readSoundboardFile(String path) async => null;

Future<String?> addSoundboardFile(String name, Uint8List bytes) async => null;

Future<void> deleteSoundboardFile(String path) async {}

Future<bool> openSoundboardFolder() async => false;
