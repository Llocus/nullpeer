bool darkSquare(int index) => (index ~/ 8 + index % 8).isOdd;

class CheckersMove {
  const CheckersMove(this.path, [this.captured = const []]);

  final List<int> path;
  final List<int> captured;

  bool get capture => captured.isNotEmpty;

  String get text => path.join(capture ? 'x' : '-');

  static CheckersMove? parse(String value) {
    final separator = value.contains('x') ? 'x' : '-';
    final parts = value.split(separator).map(int.tryParse).toList();
    if (parts.length < 2 || parts.length > 33 || parts.any((part) => part == null || part < 0 || part > 63)) return null;
    return CheckersMove([for (final part in parts) part!]);
  }

  @override
  bool operator ==(Object other) {
    if (other is! CheckersMove || other.path.length != path.length) return false;
    for (var index = 0; index < path.length; index++) {
      if (other.path[index] != path[index]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(path);

  @override
  String toString() => text;
}

enum CheckersOutcome { playing, whiteWins, blackWins, draw }

class CheckersPosition {
  const CheckersPosition(this.squares, this.whiteToMove, [this.quietMoves = 0]);

  final List<String> squares;
  final bool whiteToMove;
  final int quietMoves;

  factory CheckersPosition.initial() {
    final squares = List<String>.filled(64, '');
    for (var index = 0; index < 64; index++) {
      if (!darkSquare(index)) continue;
      if (index ~/ 8 < 3) squares[index] = 'b';
      if (index ~/ 8 > 4) squares[index] = 'w';
    }
    return CheckersPosition(squares, true);
  }

  static CheckersPosition? parse(String board, {bool whiteToMove = true, int quietMoves = 0}) {
    final clean = board.replaceAll(RegExp(r'\s'), '');
    if (clean.length != 64 || quietMoves < 0 || quietMoves > 1000) return null;
    final squares = <String>[];
    for (var index = 0; index < 64; index++) {
      final char = clean[index];
      if (char == '.') {
        squares.add('');
      } else if ('wWbB'.contains(char) && darkSquare(index)) {
        squares.add(char);
      } else {
        return null;
      }
    }
    return CheckersPosition(squares, whiteToMove, quietMoves);
  }

  String get board => squares.map((square) => square.isEmpty ? '.' : square).join();

  static bool isWhite(String piece) => piece == 'w' || piece == 'W';

  static bool isKing(String piece) => piece == 'W' || piece == 'B';

  bool _own(String piece) => piece.isNotEmpty && isWhite(piece) == whiteToMove;

  bool _enemy(String piece) => piece.isNotEmpty && isWhite(piece) != whiteToMove;

  static const _directions = [(-1, -1), (-1, 1), (1, -1), (1, 1)];

  static bool _inside(int rank, int file) => rank >= 0 && rank < 8 && file >= 0 && file < 8;

  List<CheckersMove> legalMoves() {
    final captures = <CheckersMove>[
      for (var index = 0; index < 64; index++)
        if (_own(squares[index])) ..._capturesFrom(index),
    ];
    if (captures.isNotEmpty) {
      final most = captures.map((move) => move.captured.length).reduce((a, b) => a > b ? a : b);
      return [
        for (final move in captures)
          if (move.captured.length == most) move,
      ];
    }
    final moves = <CheckersMove>[];
    for (var index = 0; index < 64; index++) {
      final piece = squares[index];
      if (!_own(piece)) continue;
      for (final (dr, df) in _directions) {
        if (!isKing(piece) && dr != (whiteToMove ? -1 : 1)) continue;
        var rank = index ~/ 8 + dr;
        var file = index % 8 + df;
        while (_inside(rank, file) && squares[rank * 8 + file].isEmpty) {
          moves.add(CheckersMove([index, rank * 8 + file]));
          if (!isKing(piece)) break;
          rank += dr;
          file += df;
        }
      }
    }
    return moves;
  }

  List<CheckersMove> _capturesFrom(int origin) {
    final piece = squares[origin];
    final board = List<String>.of(squares)..[origin] = '';
    final found = <CheckersMove>[];

    void search(int position, List<int> path, List<int> taken) {
      var extended = false;
      for (final (dr, df) in _directions) {
        var rank = position ~/ 8 + dr;
        var file = position % 8 + df;
        if (isKing(piece)) {
          while (_inside(rank, file) && board[rank * 8 + file].isEmpty) {
            rank += dr;
            file += df;
          }
        }
        if (!_inside(rank, file)) continue;
        final target = rank * 8 + file;
        if (!_enemy(board[target]) || taken.contains(target)) continue;
        var landRank = rank + dr;
        var landFile = file + df;
        while (_inside(landRank, landFile) && board[landRank * 8 + landFile].isEmpty) {
          extended = true;
          search(landRank * 8 + landFile, [...path, landRank * 8 + landFile], [...taken, target]);
          if (!isKing(piece)) break;
          landRank += dr;
          landFile += df;
        }
      }
      if (!extended && path.length > 1) found.add(CheckersMove(path, taken));
    }

    search(origin, [origin], const []);
    return found;
  }

  CheckersPosition? play(CheckersMove move) {
    final legal = legalMoves().where((candidate) => candidate == move).firstOrNull;
    if (legal == null) return null;
    final next = List<String>.of(squares);
    final piece = next[legal.path.first];
    next[legal.path.first] = '';
    for (final square in legal.captured) {
      next[square] = '';
    }
    final end = legal.path.last;
    final promote = !isKing(piece) && end ~/ 8 == (whiteToMove ? 0 : 7);
    next[end] = promote ? piece.toUpperCase() : piece;
    return CheckersPosition(next, !whiteToMove, legal.capture || !isKing(piece) ? 0 : quietMoves + 1);
  }

  CheckersOutcome get outcome {
    if (legalMoves().isEmpty) return whiteToMove ? CheckersOutcome.blackWins : CheckersOutcome.whiteWins;
    if (quietMoves >= 40) return CheckersOutcome.draw;
    return CheckersOutcome.playing;
  }

  int count(bool white) => squares.where((square) => square.isNotEmpty && isWhite(square) == white).length;
}
