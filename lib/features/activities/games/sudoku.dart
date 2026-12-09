import 'dart:math';

enum SudokuLevel {
  easy(40),
  medium(32),
  hard(27),
  expert(23);

  const SudokuLevel(this.clues);

  final int clues;
}

const sudokuCells = 81;
const _all = 0x3FE;

int sudokuRow(int cell) => cell ~/ 9;

int sudokuColumn(int cell) => cell % 9;

int sudokuBox(int cell) => sudokuRow(cell) ~/ 3 * 3 + sudokuColumn(cell) ~/ 3;

bool sudokuPeers(int a, int b) => a != b && (sudokuRow(a) == sudokuRow(b) || sudokuColumn(a) == sudokuColumn(b) || sudokuBox(a) == sudokuBox(b));

class SudokuPuzzle {
  const SudokuPuzzle({required this.level, required this.givens, required this.solution});

  final SudokuLevel level;
  final List<int> givens;
  final List<int> solution;

  int get clues => givens.where((value) => value != 0).length;

  static SudokuPuzzle generate(SudokuLevel level, {Random? random}) {
    final rng = random ?? Random.secure();
    final watch = Stopwatch()..start();
    SudokuPuzzle? best;
    while (best == null || (best.clues > level.clues && watch.elapsedMilliseconds < 1500)) {
      final attempt = _attempt(level, rng);
      if (best == null || attempt.clues < best.clues) best = attempt;
    }
    return best;
  }

  static SudokuPuzzle _attempt(SudokuLevel level, Random rng) {
    final solution = List<int>.filled(sudokuCells, 0);
    _fill(solution, rng);
    final givens = List<int>.of(solution);
    var clues = sudokuCells;
    bool remove(List<int> cells) {
      final kept = [for (final cell in cells) givens[cell]];
      for (final cell in cells) {
        givens[cell] = 0;
      }
      if (countSolutions(givens, limit: 2) == 1) {
        clues -= cells.length;
        return true;
      }
      for (var index = 0; index < cells.length; index++) {
        givens[cells[index]] = kept[index];
      }
      return false;
    }

    final order = List<int>.generate(sudokuCells, (index) => index)..shuffle(rng);
    for (final cell in order) {
      final mirror = sudokuCells - 1 - cell;
      if (clues - (mirror == cell ? 1 : 2) < level.clues) break;
      if (givens[cell] != 0 && givens[mirror] != 0) remove({cell, mirror}.toList());
    }
    for (final cell in order) {
      if (clues <= level.clues) break;
      if (givens[cell] != 0) remove([cell]);
    }
    return SudokuPuzzle(level: level, givens: givens, solution: solution);
  }

  static bool _fill(List<int> grid, Random rng) {
    final cell = _bestCell(grid);
    if (cell == null) return true;
    final digits = _digits(_candidates(grid, cell))..shuffle(rng);
    for (final digit in digits) {
      grid[cell] = digit;
      if (_fill(grid, rng)) return true;
    }
    grid[cell] = 0;
    return false;
  }
}

int _candidates(List<int> grid, int cell) {
  var used = 0;
  final row = sudokuRow(cell);
  final column = sudokuColumn(cell);
  final boxRow = row ~/ 3 * 3;
  final boxColumn = column ~/ 3 * 3;
  for (var index = 0; index < 9; index++) {
    used |= 1 << grid[row * 9 + index];
    used |= 1 << grid[index * 9 + column];
    used |= 1 << grid[(boxRow + index ~/ 3) * 9 + boxColumn + index % 3];
  }
  return _all & ~used;
}

List<int> _digits(int mask) => [
  for (var digit = 1; digit <= 9; digit++)
    if (mask & (1 << digit) != 0) digit,
];

int _bits(int mask) {
  var count = 0;
  for (var value = mask; value != 0; value &= value - 1) {
    count++;
  }
  return count;
}

int? _bestCell(List<int> grid) {
  int? best;
  var fewest = 10;
  for (var cell = 0; cell < sudokuCells; cell++) {
    if (grid[cell] != 0) continue;
    final count = _bits(_candidates(grid, cell));
    if (count < fewest) {
      best = cell;
      fewest = count;
      if (count <= 1) break;
    }
  }
  return best;
}

int countSolutions(List<int> grid, {int limit = 2}) {
  final work = List<int>.of(grid);
  for (var cell = 0; cell < sudokuCells; cell++) {
    final value = work[cell];
    if (value == 0) continue;
    work[cell] = 0;
    final allowed = _candidates(work, cell) & (1 << value) != 0;
    work[cell] = value;
    if (!allowed) return 0;
  }
  var found = 0;
  bool search() {
    final cell = _bestCell(work);
    if (cell == null) return ++found >= limit;
    for (final digit in _digits(_candidates(work, cell))) {
      work[cell] = digit;
      if (search()) return true;
    }
    work[cell] = 0;
    return false;
  }

  search();
  return found;
}

class _Move {
  _Move(List<int> values, List<int> notes) : values = List<int>.of(values), notes = List<int>.of(notes);

  final List<int> values;
  final List<int> notes;
}

class SudokuGame {
  SudokuGame(this.puzzle) : values = List<int>.of(puzzle.givens), notes = List<int>.filled(sudokuCells, 0);

  SudokuGame._(this.puzzle, this.values, this.notes, this.mistakes, this.hints, this.seconds);

  final SudokuPuzzle puzzle;
  final List<int> values;
  final List<int> notes;
  final List<_Move> _history = [];
  int mistakes = 0;
  int hints = 0;
  int seconds = 0;

  bool isGiven(int cell) => puzzle.givens[cell] != 0;

  bool isWrong(int cell) => values[cell] != 0 && values[cell] != puzzle.solution[cell];

  bool get solved {
    for (var cell = 0; cell < sudokuCells; cell++) {
      if (values[cell] != puzzle.solution[cell]) return false;
    }
    return true;
  }

  bool get started => _history.isNotEmpty || hints > 0 || mistakes > 0 || seconds > 0;

  bool get canUndo => _history.isNotEmpty;

  int placed(int digit) {
    var count = 0;
    for (var cell = 0; cell < sudokuCells; cell++) {
      if (values[cell] == digit && !isWrong(cell)) count++;
    }
    return count;
  }

  bool hasNote(int cell, int digit) => notes[cell] & (1 << digit) != 0;

  void _record() => _history.add(_Move(values, notes));

  bool enter(int cell, int digit) {
    if (isGiven(cell) || solved || values[cell] == digit) return false;
    _record();
    values[cell] = digit;
    notes[cell] = 0;
    if (digit != puzzle.solution[cell]) {
      mistakes++;
      return true;
    }
    for (var other = 0; other < sudokuCells; other++) {
      if (sudokuPeers(cell, other)) notes[other] &= ~(1 << digit);
    }
    return true;
  }

  bool toggleNote(int cell, int digit) {
    if (isGiven(cell) || solved || values[cell] != 0) return false;
    _record();
    notes[cell] ^= 1 << digit;
    return true;
  }

  bool erase(int cell) {
    if (isGiven(cell) || solved || (values[cell] == 0 && notes[cell] == 0)) return false;
    _record();
    values[cell] = 0;
    notes[cell] = 0;
    return true;
  }

  bool undo() {
    if (_history.isEmpty || solved) return false;
    final move = _history.removeLast();
    values.setAll(0, move.values);
    notes.setAll(0, move.notes);
    return true;
  }

  int? hint(int? selected) {
    if (solved) return null;
    bool open(int cell) => values[cell] != puzzle.solution[cell];
    var cell = selected != null && open(selected) ? selected : null;
    if (cell == null) {
      final known = [for (var index = 0; index < sudokuCells; index++) isWrong(index) ? 0 : values[index]];
      var fewest = 10;
      for (var index = 0; index < sudokuCells; index++) {
        if (!open(index)) continue;
        final count = _bits(_candidates(known, index));
        if (count < fewest) {
          cell = index;
          fewest = count;
        }
      }
    }
    if (cell == null) return null;
    _record();
    final digit = values[cell] = puzzle.solution[cell];
    notes[cell] = 0;
    hints++;
    for (var other = 0; other < sudokuCells; other++) {
      if (sudokuPeers(cell, other)) notes[other] &= ~(1 << digit);
    }
    return cell;
  }

  Map<String, dynamic> toJson() => {
    'level': puzzle.level.name,
    'givens': puzzle.givens.join(),
    'solution': puzzle.solution.join(),
    'values': values.join(),
    'notes': notes,
    'mistakes': mistakes,
    'hints': hints,
    'seconds': seconds,
  };

  static SudokuGame? fromJson(Object? json) {
    if (json is! Map) return null;
    List<int>? digits(Object? text) {
      if (text is! String || !RegExp(r'^[0-9]{81}$').hasMatch(text)) return null;
      return [for (final char in text.split('')) int.parse(char)];
    }

    final level = SudokuLevel.values.where((level) => level.name == json['level']).firstOrNull;
    final givens = digits(json['givens']);
    final solution = digits(json['solution']);
    final values = digits(json['values']);
    final notes = json['notes'];
    if (level == null || givens == null || solution == null || values == null) return null;
    if (notes is! List || notes.length != sudokuCells || notes.any((note) => note is! int)) return null;
    if (solution.contains(0) || countSolutions(solution, limit: 1) != 1) return null;
    for (var cell = 0; cell < sudokuCells; cell++) {
      if (givens[cell] != 0 && (givens[cell] != solution[cell] || values[cell] != givens[cell])) return null;
    }
    int count(Object? value) => value is int && value >= 0 ? value : 0;
    return SudokuGame._(
      SudokuPuzzle(level: level, givens: givens, solution: solution),
      values,
      [for (final note in notes) (note as int) & _all],
      count(json['mistakes']),
      count(json['hints']),
      count(json['seconds']),
    );
  }
}
