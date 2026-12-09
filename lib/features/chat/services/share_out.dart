import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';

bool get shareOutAvailable => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

Future<bool> shareOut({String? text, String? path, String? name}) async {
  if (!shareOutAvailable) return false;
  final t = (text ?? '').trim();
  final hasFile = path != null && path.isNotEmpty && File(path).existsSync();
  if (!hasFile && t.isEmpty) return false;
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: t.isEmpty ? null : t,
        files: hasFile ? [XFile(path, name: (name ?? '').isEmpty ? null : name)] : null,
      ),
    );
    return true;
  } catch (_) {
    return false;
  }
}
