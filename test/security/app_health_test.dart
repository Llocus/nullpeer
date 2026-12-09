import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/features/security/services/app_health_service.dart';
import 'package:nullpeer/features/security/widgets/app_health_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await I18n.instance.setPreference(AppLanguage.english);
    AppHealthService.instance.resetForTest();
  });

  group('AppHealthService unit tests', () {
    test('summary calculates correct delivery and violation totals', () {
      final health = AppHealthService.instance;
      health.count('entrega_enviada', 10);
      health.count('entrega_confirmada', 8);
      health.count('entrega_sem_confirmacao', 2);
      health.count('entrega_desistiu', 1);
      health.count('msg_rx_perdida_timeout', 3);
      health.check('duplicate_messages', false, value: 2);
      health.check('missing_channel', false);

      final summary = health.summary();
      expect(summary['enviadas'], 10);
      expect(summary['confirmadas'], 8);
      expect(summary['sem_confirmacao'], 2);
      expect(summary['desistencias'], 1);
      expect(summary['perdidas_ao_receber'], 3);
      expect(summary['verificacoes_que_falharam'], 2);
    });

    test('buildReport generates formatted report without PII', () {
      final health = AppHealthService.instance;
      final fixedDate = DateTime.utc(2026, 11, 17, 12, 0, 0);
      health.clock = () => fixedDate;
      health.count('entrega_enviada', 5);
      health.count('entrega_confirmada', 4);
      health.count('entrega_sem_confirmacao', 1);
      health.check('list_duplicate', false, value: 1);
      health.record('p2p_connected peer=device123');

      final report = health.buildReport();
      expect(report, contains('NullPeer: health report'));
      expect(report, contains('Generated at 2026-11-17T12:00:00.000Z'));
      expect(report, contains('(no messages, names, accounts, keys or addresses)'));
      expect(report, contains('enviadas: 5'));
      expect(report, contains('sem_confirmacao: 1'));
      expect(report, contains('list_duplicate: 1'));
      expect(report, contains('p2p_connected peer=device123'));
    });

    test('duplicates correctly identifies repeated non-empty string IDs', () {
      expect(AppHealthService.duplicates(['a', 'b', 'c']), 0);
      expect(AppHealthService.duplicates(['a', 'b', 'a', 'c', 'b']), 2);
      expect(AppHealthService.duplicates(['', null, '', 'a']), 0);
    });
  });

  group('AppHealthCard widget tests', () {
    testWidgets('renders card and opens dialog with copy action', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') return null;
        return null;
      });

      final health = AppHealthService.instance;
      health.count('entrega_enviada', 12);
      health.count('entrega_confirmada', 12);

      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppHealthCard())));

      expect(find.byKey(const ValueKey('cartao_saude')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cartao_saude')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('dialogo_saude')), findsOneWidget);
      expect(find.byKey(const ValueKey('saude_copiar')), findsOneWidget);
      expect(find.byKey(const ValueKey('saude_enviadas')), findsOneWidget);
      expect(find.text('12'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('saude_copiar')));
      await tester.pumpAndSettle();
      expect(find.text('Report copied.'), findsOneWidget);
    });
  });
}
