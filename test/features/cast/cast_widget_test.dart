import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/cast/models/cast_device.dart';
import 'package:nullpeer/features/cast/services/cast_media_server.dart';
import 'package:nullpeer/features/cast/widgets/cast_button.dart';
import 'package:nullpeer/features/cast/widgets/cast_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CastDialog Widget', () {
    testWidgets('shows discovered TVs and handles device selection', (tester) async {
      final mockDevice = CastDevice(
        id: 'mock_tv',
        name: 'Sony Bravia 4K',
        address: InternetAddress('192.168.1.150'),
        controlUrl: Uri.parse('http://192.168.1.150:8000/control'),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CastDialog(source: MemoryMediaSource(Uint8List(100)), filename: 'clip.mp4', title: 'Movie Clip', discoverOverride: () async => [mockDevice]),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Cast to TV'), findsOneWidget);
      expect(find.text('Sony Bravia 4K'), findsOneWidget);
      expect(find.text('192.168.1.150'), findsOneWidget);

      await tester.tap(find.text('Sony Bravia 4K'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('tv_status')), findsOneWidget);
    });

    testWidgets('shows none found message if discovery returns empty', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CastDialog(source: MemoryMediaSource(Uint8List(100)), filename: 'clip.mp4', title: 'Movie Clip', discoverOverride: () async => []),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('tv_none_found')), findsOneWidget);
    });
  });

  group('CastButton Widget', () {
    testWidgets('renders cast button and opens dialog', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CastButton(source: MemoryMediaSource(Uint8List(50)), filename: 'song.mp3', title: 'My Song', discoverOverride: () async => []),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final button = find.byKey(const ValueKey('cast_tv_button'));
      expect(button, findsOneWidget);

      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(find.byType(CastDialog), findsOneWidget);
    });
  });
}
