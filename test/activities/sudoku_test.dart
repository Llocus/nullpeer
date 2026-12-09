import 'dart:math';

import 'package:nullpeer/features/activities/games/sudoku.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool validSolution(List<int> grid) {
    for (var unit = 0; unit < 9; unit++) {
      final row = {for (var index = 0; index < 9; index++) grid[unit * 9 + index]};
      final column = {for (var index = 0; index < 9; index++) grid[index * 9 + unit]};
      final box = {
        for (var cell = 0; cell < sudokuCells; cell++)
          if (sudokuBox(cell) == unit) grid[cell],
      };
      for (final set in [row, column, box]) {
        if (set.length != 9 || set.contains(0)) return false;
      }
    }
    return true;
  }

  test('every level generates a valid puzzle with exactly one solution', () {
    for (final level in SudokuLevel.values) {
      final watch = Stopwatch()..start();
      final puzzle = SudokuPuzzle.generate(level, random: Random(level.index + 7));
      expect(watch.elapsedMilliseconds, lessThan(2500), reason: level.name);
      expect(validSolution(puzzle.solution), isTrue);
      expect(countSolutions(puzzle.givens), 1);
      for (var cell = 0; cell < sudokuCells; cell++) {
        if (puzzle.givens[cell] != 0) expect(puzzle.givens[cell], puzzle.solution[cell]);
      }
      expect(puzzle.clues, lessThanOrEqualTo(level == SudokuLevel.expert ? level.clues + 3 : level.clues));
    }
  });

  test('harder levels give fewer clues', () {
    final clues = [for (final level in SudokuLevel.values) SudokuPuzzle.generate(level, random: Random(3)).clues];
    for (var index = 1; index < clues.length; index++) {
      expect(clues[index], lessThan(clues[index - 1]));
    }
  });

  test('a grid with two solutions or a clash is not unique', () {
    final puzzle = SudokuPuzzle.generate(SudokuLevel.easy, random: Random(1));
    expect(countSolutions(List<int>.filled(sudokuCells, 0)), 2);
    final clash = List<int>.of(puzzle.givens);
    final empty = clash.indexOf(0);
    final peer = List<int>.generate(sudokuCells, (index) => index).firstWhere((cell) => sudokuPeers(empty, cell) && clash[cell] != 0);
    clash[empty] = clash[peer];
    expect(countSolutions(clash), 0);
  });

  test('moves count mistakes, clear notes of peers, undo and finish the game', () {
    final game = SudokuGame(SudokuPuzzle.generate(SudokuLevel.easy, random: Random(2)));
    final open = game.values.indexOf(0);
    final answer = game.puzzle.solution[open];
    final wrong = answer % 9 + 1;
    expect(game.enter(game.puzzle.givens.indexWhere((value) => value != 0), 1), isFalse);

    final peer = List<int>.generate(sudokuCells, (index) => index).firstWhere((cell) => sudokuPeers(open, cell) && game.values[cell] == 0);
    expect(game.toggleNote(peer, answer), isTrue);
    expect(game.hasNote(peer, answer), isTrue);

    expect(game.enter(open, wrong), isTrue);
    expect(game.isWrong(open), isTrue);
    expect(game.mistakes, 1);
    expect(game.hasNote(peer, answer), isTrue);

    expect(game.enter(open, answer), isTrue);
    expect(game.isWrong(open), isFalse);
    expect(game.hasNote(peer, answer), isFalse);

    expect(game.undo(), isTrue);
    expect(game.values[open], wrong);
    expect(game.hasNote(peer, answer), isTrue);
    expect(game.erase(open), isTrue);
    expect(game.values[open], 0);

    while (!game.solved) {
      expect(game.hint(null), isNotNull);
    }
    expect(game.placed(5), 9);
    expect(game.enter(open, wrong), isFalse);
    expect(game.hint(null), isNull);
  });

  test('a hint fills the selected cell first', () {
    final game = SudokuGame(SudokuPuzzle.generate(SudokuLevel.medium, random: Random(4)));
    final open = game.values.lastIndexOf(0);
    expect(game.hint(open), open);
    expect(game.values[open], game.puzzle.solution[open]);
    expect(game.hints, 1);
  });

  test('a saved game comes back and broken data is refused', () {
    final game = SudokuGame(SudokuPuzzle.generate(SudokuLevel.hard, random: Random(5)));
    final open = game.values.indexOf(0);
    game.toggleNote(open, 4);
    game.seconds = 75;
    final restored = SudokuGame.fromJson(game.toJson())!;
    expect(restored.puzzle.level, SudokuLevel.hard);
    expect(restored.values, game.values);
    expect(restored.hasNote(open, 4), isTrue);
    expect(restored.seconds, 75);

    final tampered = game.toJson()..['givens'] = '1' * sudokuCells;
    expect(SudokuGame.fromJson(tampered), isNull);
    expect(SudokuGame.fromJson({'level': 'impossible'}), isNull);
    expect(SudokuGame.fromJson('text'), isNull);
  });
}
