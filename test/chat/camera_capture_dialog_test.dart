import 'dart:io';
import 'dart:typed_data';

import 'package:nullpeer/features/chat/widgets/camera_capture_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeCameraSession implements CameraSession {
  FakeCameraSession({this.error});
  bool opened = false;
  bool closed = false;
  final String? error;
  Uint8List? photoBytes;
  File? videoFile;

  @override
  Future<void> open() async {
    if (error != null) throw Exception(error);
    opened = true;
  }

  @override
  Widget preview() => const SizedBox(key: ValueKey('fake_preview'));

  @override
  Future<Uint8List?> photo() async => photoBytes;

  @override
  bool get canRecordVideo => false;

  @override
  bool get canFlip => true;

  @override
  Future<void> flip() async {}

  @override
  Future<void> startRecording(String path) async {}

  @override
  Future<File?> stopRecording() async => videoFile;

  @override
  Future<void> close() async {
    closed = true;
  }
}

Widget wrap(Widget child, CameraSession Function() factory) => ProviderScope(
  overrides: [cameraSessionFactoryProvider.overrideWithValue(factory)],
  child: MaterialApp(home: Scaffold(body: child)),
);

void main() {
  testWidgets('shows close and capture buttons when camera opens', (tester) async {
    final fake = FakeCameraSession();
    await tester.pumpWidget(wrap(const CameraCaptureDialog(), () => fake));
    await tester.pump();

    expect(fake.opened, isTrue);
    expect(find.byKey(const ValueKey('camera_fechar')), findsOneWidget);
    expect(find.byKey(const ValueKey('camera_disparar')), findsOneWidget);
  });

  testWidgets('shows error message when camera fails to open', (tester) async {
    final fake = FakeCameraSession(error: 'no camera');
    await tester.pumpWidget(wrap(const CameraCaptureDialog(), () => fake));
    await tester.pump();

    expect(find.textContaining('Camera'), findsWidgets);
  });

  testWidgets('close button pops the dialog', (tester) async {
    final fake = FakeCameraSession();
    await tester.pumpWidget(wrap(const CameraCaptureDialog(), () => fake));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('camera_fechar')));
    await tester.pumpAndSettle();

    expect(find.byType(CameraCaptureDialog), findsNothing);
  });
}
