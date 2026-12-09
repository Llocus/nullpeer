import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nullpeer/features/security/services/ephemeral_timer_service.dart';
import 'package:nullpeer/features/security/services/key_verification_service.dart';
import 'package:nullpeer/features/security/widgets/ephemeral_settings_dialog.dart';
import 'package:nullpeer/features/security/widgets/safety_number_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    KeyVerificationService.pins = SharedPrefsPinStore('test_owner');
  });

  group('SafetyNumberDialog', () {
    testWidgets('renders safety number and visual fingerprint', (tester) async {
      const mySignPub = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';
      const peerId = 'peer_123';
      const peerKey = 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SafetyNumberDialog(mySignPubB64: mySignPub, peerId: peerId, peerName: 'Alice', peerKeyB64: peerKey),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.textContaining('Alice'), findsWidgets);
      expect(find.byType(CustomPaint), findsWidgets);
      expect(find.text('Mark as verified'), findsOneWidget);
    });

    testWidgets('toggles verification state and calls onVerified', (tester) async {
      const mySignPub = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';
      const peerId = 'peer_123';
      const peerKey = 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=';
      var verifiedCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SafetyNumberDialog(mySignPubB64: mySignPub, peerId: peerId, peerName: 'Alice', peerKeyB64: peerKey, onVerified: () => verifiedCalled = true),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final verifyButton = find.byKey(const ValueKey('safety_verify_button'));
      expect(verifyButton, findsOneWidget);

      await tester.tap(verifyButton);
      await tester.pumpAndSettle();

      expect(verifiedCalled, isTrue);
      expect(find.text('Marked as verified'), findsOneWidget);
    });
  });

  group('EphemeralSettingsDialog', () {
    testWidgets('renders all options and selects one', (tester) async {
      EphemeralDuration? selected;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EphemeralSettingsDialog(current: EphemeralDuration.oneHour, onSelect: (val) => selected = val),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Disappearing Messages'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('1 hour'), findsOneWidget);
      expect(find.text('24 hours'), findsOneWidget);
      expect(find.text('7 days'), findsOneWidget);

      await tester.tap(find.text('24 hours'));
      await tester.pumpAndSettle();

      expect(selected, EphemeralDuration.twentyFourHours);
    });

    testWidgets('can select Off', (tester) async {
      EphemeralDuration? selected = EphemeralDuration.sevenDays;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EphemeralSettingsDialog(current: EphemeralDuration.sevenDays, onSelect: (val) => selected = val),
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.text('Off'));
      await tester.pumpAndSettle();

      expect(selected, isNull);
    });
  });
}
