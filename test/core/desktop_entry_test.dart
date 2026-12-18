import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/platform/desktop_entry.dart';

void main() {
  test('the launcher is tied to the app window so the taskbar can show its unread count', () async {
    final data = await Directory.systemTemp.createTemp('entry');
    addTearDown(() => data.delete(recursive: true));
    final file = File('${data.path}/applications/nullpeer.desktop')..createSync(recursive: true);
    file.writeAsStringSync('[Desktop Entry]\nName=NullPeer\nStartupWMClass=nullpeer\nIcon=nullpeer\n');
    await DesktopEntry.repair(environment: {'XDG_DATA_HOME': data.path});
    expect(file.readAsStringSync(), '[Desktop Entry]\nName=NullPeer\nStartupWMClass=com.nullpeer.app\nIcon=nullpeer\n');
    await DesktopEntry.repair(environment: {'XDG_DATA_HOME': data.path});
    expect(file.readAsStringSync(), contains('StartupWMClass=com.nullpeer.app\nIcon'));
  });

  test('an entry without a window class gets one', () {
    expect(DesktopEntry.repaired('[Desktop Entry]\nName=NullPeer\n'), '[Desktop Entry]\nStartupWMClass=com.nullpeer.app\nName=NullPeer\n');
  });
}
