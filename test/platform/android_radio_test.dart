import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the app cannot ask Android to keep mobile data on next to Wi-Fi', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final permission = RegExp(r'<uses-permission[^>]*CHANGE_NETWORK_STATE[^>]*>').firstMatch(manifest)?.group(0);
    expect(permission, contains('tools:node="remove"'));
  });
}
