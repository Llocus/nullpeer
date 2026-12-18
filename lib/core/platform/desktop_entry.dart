import 'dart:io';

import 'package:flutter/foundation.dart';

class DesktopEntry {
  DesktopEntry._();

  static const windowClass = 'com.nullpeer.app';
  static final _classLine = RegExp(r'^StartupWMClass=.*$', multiLine: true);

  static String repaired(String content) {
    const line = 'StartupWMClass=$windowClass';
    if (_classLine.hasMatch(content)) return content.replaceAll(_classLine, line);
    final header = content.indexOf('[Desktop Entry]');
    if (header < 0) return content;
    final end = content.indexOf('\n', header);
    return end < 0 ? '$content\n$line\n' : '${content.substring(0, end + 1)}$line\n${content.substring(end + 1)}';
  }

  static Future<void> repair({Map<String, String>? environment}) async {
    if (kIsWeb || !Platform.isLinux) return;
    final values = environment ?? Platform.environment;
    final home = values['HOME'];
    final data = values['XDG_DATA_HOME'] ?? (home == null ? null : '$home/.local/share');
    if (data == null) return;
    final file = File('$data/applications/nullpeer.desktop');
    try {
      if (!await file.exists()) return;
      final content = await file.readAsString();
      final fixed = repaired(content);
      if (fixed != content) await file.writeAsString(fixed, flush: true);
    } on FileSystemException {
      return;
    }
  }
}
