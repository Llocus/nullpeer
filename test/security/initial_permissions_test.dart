import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/features/security/models/app_permission.dart';
import 'package:nullpeer/features/security/services/permission_manager.dart';
import 'package:nullpeer/features/security/widgets/initial_permissions_gate.dart';
import 'package:nullpeer/features/security/widgets/permissions_card.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakePermissionManager implements PermissionManager {
  FakePermissionManager({this.applicable = true, Map<AppPermission, bool>? initial, this.toGrant = const {}, this.denyForever = false}) {
    _status = {for (final p in AppPermission.values) p: initial?[p] ?? false};
  }

  @override
  final bool applicable;
  late Map<AppPermission, bool> _status;
  final Set<AppPermission> toGrant;
  final bool denyForever;
  int requests = 0;
  int settingsOpened = 0;
  bool _permanentlyDenied = false;

  @override
  Future<Map<AppPermission, bool>> status() async => Map.of(_status);

  @override
  Future<Map<AppPermission, bool>> requestMissing() async {
    requests++;
    for (final p in AppPermission.values) {
      if (_status[p] == true) continue;
      if (toGrant.contains(p)) {
        _status[p] = true;
      } else if (denyForever) {
        _permanentlyDenied = true;
      }
    }
    return Map.of(_status);
  }

  @override
  Future<PermissionOutcome> request(AppPermission permission) async {
    requests++;
    if (toGrant.contains(permission)) {
      _status[permission] = true;
      return PermissionOutcome.granted;
    }
    if (denyForever) _permanentlyDenied = true;
    return denyForever ? PermissionOutcome.blocked : PermissionOutcome.denied;
  }

  @override
  Future<bool> anyPermanentlyDenied() async => _permanentlyDenied;

  @override
  Future<void> openSettings() async {
    settingsOpened++;
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await I18n.instance.setPreference(AppLanguage.english);
  });

  group('InitialPermissionsGate', () {
    testWidgets('non-applicable platform goes directly to child', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: InitialPermissionsGate(manager: FakePermissionManager(applicable: false), child: const Text('app_home')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('app_home'), findsOneWidget);
    });

    testWidgets('already seen goes directly to child', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: InitialPermissionsGate(manager: FakePermissionManager(applicable: true), alreadySeen: () async => true, child: const Text('app_home')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('app_home'), findsOneWidget);
      expect(find.byKey(const ValueKey('permissoes_titulo')), findsNothing);
    });

    testWidgets('all permissions already granted marks as seen and goes to child', (tester) async {
      var marked = false;
      await tester.pumpWidget(
        MaterialApp(
          home: InitialPermissionsGate(
            manager: FakePermissionManager(applicable: true, initial: {for (final p in AppPermission.values) p: true}),
            alreadySeen: () async => false,
            markAsSeen: () async => marked = true,
            child: const Text('app_home'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('app_home'), findsOneWidget);
      expect(marked, isTrue);
    });

    testWidgets('first run with missing permissions displays InitialPermissionsScreen', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final manager = FakePermissionManager(applicable: true, toGrant: AppPermission.values.toSet());
      var marked = false;

      await tester.pumpWidget(
        MaterialApp(
          home: InitialPermissionsGate(manager: manager, alreadySeen: () async => false, markAsSeen: () async => marked = true, child: const Text('app_home')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('permissoes_titulo')), findsOneWidget);
      for (final p in AppPermission.values) {
        expect(find.byKey(ValueKey('permissao_${p.keyName}')), findsOneWidget);
      }
      expect(find.text('app_home'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('permissoes_permitir_tudo')));
      await tester.pumpAndSettle();
      expect(manager.requests, 1);
      expect(find.byKey(const ValueKey('permissoes_permitir_tudo')), findsNothing);

      final continueBtn = find.byKey(const ValueKey('permissoes_continuar'));
      expect(tester.widget(continueBtn), isA<FilledButton>());

      await tester.tap(continueBtn);
      await tester.pumpAndSettle();
      expect(find.text('app_home'), findsOneWidget);
      expect(marked, isTrue);
    });

    testWidgets('leaving the first-launch screen counts as the call permissions prompt', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = AppPreferences(await SharedPreferences.getInstance());
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appPreferencesProvider.overrideWithValue(preferences)],
          child: MaterialApp(
            home: InitialPermissionsGate(manager: FakePermissionManager(applicable: true), child: const Text('app_home')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('permissoes_continuar')));
      await tester.pumpAndSettle();
      expect(find.text('app_home'), findsOneWidget);
      expect(preferences.initialPermissionsSeen, isTrue);
      expect(preferences.callPermissionsAskedAt, greaterThan(0));
    });
  });

  group('PermissionsCard', () {
    testWidgets('renders all permissions, request button, and notification hide button', (tester) async {
      final manager = FakePermissionManager(applicable: true, initial: {AppPermission.microphone: true}, toGrant: {AppPermission.camera});
      var notificationHidden = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PermissionsCard(manager: manager, onHideNotification: () async => notificationHidden = true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final p in AppPermission.values) {
        expect(find.byKey(ValueKey('perm_${p.keyName}')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('perm_pedir')), findsOneWidget);
      expect(find.byKey(const ValueKey('perm_esconder_notificacao')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('perm_esconder_notificacao')));
      await tester.pumpAndSettle();
      expect(notificationHidden, isTrue);

      await tester.tap(find.byKey(const ValueKey('perm_pedir')));
      await tester.pumpAndSettle();
      expect(manager.requests, 1);
    });

    testWidgets('shows open settings button when permanently denied', (tester) async {
      final manager = FakePermissionManager(applicable: true, denyForever: true);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PermissionsCard(manager: manager)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('perm_pedir')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('perm_configuracoes')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('perm_configuracoes')));
      await tester.pumpAndSettle();
      expect(manager.settingsOpened, 1);
    });
  });
}
