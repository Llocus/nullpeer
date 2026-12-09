import 'package:nullpeer/core/lock/app_lock.dart';
import 'package:nullpeer/core/theme.dart';
import 'package:nullpeer/features/lock/lock_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_lock_test.dart' show FakeDevice, MemoryLockStorage, fastDerive;

void main() {
  testWidgets('the lock screen covers the app until the right PIN is typed', (tester) async {
    final lock = AppLock(storage: MemoryLockStorage(), device: FakeDevice()..biometrics = false, derive: fastDerive);
    await lock.setPin('2580');
    lock.lock();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appLockProvider.overrideWithValue(lock)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          builder: (context, child) => LockHost(child: child!),
          home: const Scaffold(body: Text('secret chats')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lock_screen')), findsOneWidget);

    for (final digit in ['1', '1', '1', '1']) {
      await tester.tap(find.byKey(ValueKey('lock_key_$digit')));
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lock_screen')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('lock_message'))).data, isNotEmpty);

    await tester.tap(find.byKey(const ValueKey('lock_forgot')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lock_forgot_confirm')).hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    for (final digit in ['2', '5', '8', '0']) {
      await tester.tap(find.byKey(ValueKey('lock_key_$digit')));
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lock_screen')), findsNothing);
    expect(find.text('secret chats').hitTestable(), findsOneWidget);
  });
}
