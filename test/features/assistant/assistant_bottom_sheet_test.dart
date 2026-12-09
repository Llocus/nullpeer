import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/accessibility/accessibility_service.dart';
import 'package:nullpeer/features/assistant/services/action_catalog.dart';
import 'package:nullpeer/features/assistant/services/device_capabilities.dart';
import 'package:nullpeer/features/assistant/widgets/assistant_bottom_sheet.dart';

class TestAppGates implements AppGates {
  AccessibilityPrefs _prefs = const AccessibilityPrefs();
  final applied = <AccessibilityPrefs>[];
  String? openedChat;
  String? calledPeer;
  bool? callWasVideo;
  String? createdServer;

  @override
  AccessibilityPrefs get prefs => _prefs;

  @override
  Future<void> setPrefs(AccessibilityPrefs p) async {
    _prefs = p;
    applied.add(p);
  }

  @override
  Future<void> downloadTranscriptionModel(String id) async {}

  @override
  bool transcriptionModelDownloaded(String id) => false;

  @override
  Future<void> openChat(String target) async => openedChat = target;

  @override
  Future<void> startCall(String target, {bool video = false}) async {
    calledPeer = target;
    callWasVideo = video;
  }

  @override
  Future<void> createServer(String name) async => createdServer = name;
}

void main() {
  testWidgets('AssistantBottomSheet parses intent and applies action', (tester) async {
    final app = TestAppGates();
    const capabilities = DeviceCapabilities(ramTotalMb: 4096, ramFreeMb: 2048, diskFreeMb: 10000, abi: 'linux_x86_64');
    final evaluations = evaluateAll(capabilities);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => AssistantBottomSheet.show(context, app: app, capabilities: capabilities, evaluations: evaluations),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Assistant'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'make the text bigger');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('Apply'), findsOneWidget);

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(app.applied.isNotEmpty, isTrue);
    expect(app.applied.last.textScale, greaterThan(1.0));
  });
}
