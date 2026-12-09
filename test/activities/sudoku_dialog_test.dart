import 'dart:convert';
import 'dart:math';

import 'package:nullpeer/features/activities/games/sudoku.dart';
import 'package:nullpeer/features/activities/widgets/apps_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SudokuGame saved;

  setUp(() {
    saved = SudokuGame(SudokuPuzzle.generate(SudokuLevel.medium, random: Random(9)));
    SharedPreferences.setMockInitialValues({'activities.sudoku': jsonEncode(saved.toJson())});
  });

  Future<void> open(WidgetTester tester, {Size size = const Size(1200, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: AppsDashboard(onOpenChat: (_) {}, onOpenServers: () {}),
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.byKey(const ValueKey('app_open_sudoku')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('app_open_sudoku')));
    await tester.pump();
    await tester.pump();
  }

  Text cellText(WidgetTester tester, int cell) =>
      tester.widget<Text>(find.descendant(of: find.byKey(ValueKey('sudoku_cell_$cell')), matching: find.byType(Text)).first);

  Future<void> waitForBoard(WidgetTester tester) async {
    for (var round = 0; round < 100 && find.byKey(const ValueKey('sudoku_board')).evaluate().isEmpty; round++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('sudoku_board')), findsOneWidget);
  }

  Future<void> closeDialog(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
  }

  testWidgets('the saved game comes back and numbers go in by tap and keyboard', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('sudoku_solo')), findsOneWidget);
    final first = saved.values.indexOf(0);
    final answer = saved.puzzle.solution[first];
    await tester.tap(find.byKey(ValueKey('sudoku_cell_$first')));
    await tester.pump();
    await tester.tap(find.byKey(ValueKey('sudoku_digit_${answer % 9 + 1}')));
    await tester.pump();
    expect(find.text('Mistakes: 1'), findsOneWidget);
    expect(cellText(tester, first).style!.color, Colors.redAccent);

    await tester.sendKeyEvent(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + answer - 1));
    await tester.pump();
    expect(cellText(tester, first).data, '$answer');
    expect(cellText(tester, first).style!.color, isNot(Colors.redAccent));

    await tester.tap(find.byKey(const ValueKey('sudoku_undo')));
    await tester.pump();
    expect(cellText(tester, first).data, '${answer % 9 + 1}');

    final second = saved.values.lastIndexOf(0);
    await tester.tap(find.byKey(ValueKey('sudoku_cell_$second')));
    await tester.tap(find.byKey(const ValueKey('sudoku_notes')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sudoku_digit_3')));
    await tester.tap(find.byKey(const ValueKey('sudoku_digit_7')));
    await tester.pump();
    final notes = find.descendant(of: find.byKey(ValueKey('sudoku_cell_$second')), matching: find.byType(Text));
    expect([for (final text in tester.widgetList<Text>(notes)) text.data].where((data) => data!.isNotEmpty), ['3', '7']);

    await closeDialog(tester);
    final stored = SudokuGame.fromJson(jsonDecode((await SharedPreferences.getInstance()).getString('activities.sudoku')!))!;
    expect(stored.hasNote(second, 7), isTrue);
    expect(stored.mistakes, 1);
  });

  testWidgets('hints finish the puzzle and a new game can start from the result', (tester) async {
    await open(tester);
    for (var count = 0; count < sudokuCells && find.byKey(const ValueKey('sudoku_solved')).evaluate().isEmpty; count++) {
      await tester.tap(find.byKey(const ValueKey('sudoku_hint')));
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('sudoku_solved')), findsOneWidget);
    expect(find.text('Solved!'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sudoku_play_again')));
    await tester.pump();
    await waitForBoard(tester);
    expect(find.byKey(const ValueKey('sudoku_solved')), findsNothing);
    await closeDialog(tester);
  });

  testWidgets('switching level mid-game asks first and then deals a new puzzle', (tester) async {
    await open(tester);
    final first = saved.values.indexOf(0);
    await tester.tap(find.byKey(ValueKey('sudoku_cell_$first')));
    await tester.tap(find.byKey(ValueKey('sudoku_digit_${saved.puzzle.solution[first]}')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sudoku_level_expert')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sudoku_confirm_new')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sudoku_confirm_new_yes')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await waitForBoard(tester);
    final givens = [
      for (var cell = 0; cell < sudokuCells; cell++)
        find.descendant(of: find.byKey(ValueKey('sudoku_cell_$cell')), matching: find.byType(Text)).evaluate().length,
    ].where((count) => count == 1).length;
    expect(givens, lessThanOrEqualTo(26));
    expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('sudoku_level_expert'))).selected, isTrue);
    await closeDialog(tester);
  });

  testWidgets('on a narrow phone the board and the controls fit without overflow', (tester) async {
    await open(tester, size: const Size(320, 640));
    expect(tester.takeException(), isNull);
    final board = tester.getSize(find.byKey(const ValueKey('sudoku_board')));
    expect(board.width, greaterThan(250));
    expect(find.byKey(const ValueKey('sudoku_digit_9')), findsOneWidget);
    await closeDialog(tester);
  });
}
