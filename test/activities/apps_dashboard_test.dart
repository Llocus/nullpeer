import 'package:nullpeer/features/activities/widgets/apps_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<List<String>> pump(WidgetTester tester, {Size size = const Size(1200, 900)}) async {
    final opened = <String>[];
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: AppsDashboard(onOpenChat: opened.add, onOpenServers: () => opened.add('servers')),
          ),
        ),
      ),
    );
    return opened;
  }

  testWidgets('apps filter by category and search, and voice rooms open the servers', (tester) async {
    final opened = await pump(tester);
    expect(find.byKey(const ValueKey('app_anydrop')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('apps_category_games')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app_anydrop')), findsNothing);
    expect(find.byKey(const ValueKey('app_word')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('apps_category_all')));
    await tester.enterText(find.byKey(const ValueKey('apps_search')), 'voice');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app_voice')), findsOneWidget);
    expect(find.byKey(const ValueKey('app_word')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('app_open_voice')));
    expect(opened, ['servers']);
  });

  testWidgets('the word of the day opens and takes guesses typed on the keyboard', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('app_open_word')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('word_solo')), findsOneWidget);
    for (final letter in 'carro'.split('')) {
      await tester.tap(find.text(letter.toUpperCase()).last);
      await tester.pump();
    }
    expect(find.text('C'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final before = tester.widgetList(find.text('P')).length;
    for (final key in [LogicalKeyboardKey.keyP, LogicalKeyboardKey.keyR, LogicalKeyboardKey.keyA, LogicalKeyboardKey.keyT, LogicalKeyboardKey.keyO]) {
      await tester.sendKeyEvent(key);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tester.widgetList(find.text('P')).length, greaterThan(before));
    await tester.tap(find.byKey(const ValueKey('word_solo_es')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('word_solo_board_es')), findsOneWidget);
  });

  testWidgets('on a phone the cards and the search use the full width', (tester) async {
    await pump(tester, size: const Size(400, 900));
    expect(tester.getSize(find.byKey(const ValueKey('app_anydrop'))).width, closeTo(400 - 24, 9));
    expect(tester.getSize(find.byKey(const ValueKey('apps_search'))).width, 400 - 32);
  });

  testWidgets('on a wide screen the cards keep the grid width', (tester) async {
    await pump(tester);
    expect(tester.getSize(find.byKey(const ValueKey('app_anydrop'))).width, lessThan(270));
  });
}
