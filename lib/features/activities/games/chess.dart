String squareName(int index) => '${String.fromCharCode(97 + index % 8)}${8 - index ~/ 8}';

int? squareIndex(String name) {
  if (name.length != 2) return null;
  final file = name.codeUnitAt(0) - 97;
  final rank = name.codeUnitAt(1) - 49;
  if (file < 0 || file > 7 || rank < 0 || rank > 7) return null;
  return (7 - rank) * 8 + file;
}

class ChessMove {
  const ChessMove(this.from, this.to, [this.promotion = '']);

  final int from;
  final int to;
  final String promotion;

  String get uci => '${squareName(from)}${squareName(to)}$promotion';

  static ChessMove? parse(String value) {
    if (value.length != 4 && value.length != 5) return null;
    final from = squareIndex(value.substring(0, 2));
    final to = squareIndex(value.substring(2, 4));
    if (from == null || to == null) return null;
    final promotion = value.length == 5 ? value[4] : '';
    if (promotion.isNotEmpty && !'qrbn'.contains(promotion)) return null;
    return ChessMove(from, to, promotion);
  }

  @override
  bool operator ==(Object other) => other is ChessMove && other.from == from && other.to == to && other.promotion == promotion;

  @override
  int get hashCode => Object.hash(from, to, promotion);

  @override
  String toString() => uci;
}

enum ChessOutcome { playing, checkmate, stalemate, insufficientMaterial, fiftyMoves, repetition }

class ChessPosition {
  const ChessPosition(this.squares, this.whiteToMove, this.castling, this.enPassant, this.halfMoves, this.fullMoves);

  final List<String> squares;
  final bool whiteToMove;
  final String castling;
  final int enPassant;
  final int halfMoves;
  final int fullMoves;

  static const initialFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  factory ChessPosition.initial() => ChessPosition.parse(initialFen)!;

  static ChessPosition? parse(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.length < 4 || parts.length > 6) return null;
    final rows = parts[0].split('/');
    if (rows.length != 8) return null;
    final squares = <String>[];
    for (final row in rows) {
      var count = 0;
      for (final char in row.split('')) {
        final digit = int.tryParse(char);
        if (digit != null) {
          if (digit < 1 || digit > 8) return null;
          squares.addAll(List.filled(digit, ''));
          count += digit;
        } else if ('PNBRQKpnbrqk'.contains(char)) {
          squares.add(char);
          count++;
        } else {
          return null;
        }
      }
      if (count != 8) return null;
    }
    if (parts[1] != 'w' && parts[1] != 'b') return null;
    final castling = parts[2] == '-' ? '' : parts[2];
    if (!RegExp(r'^[KQkq]*$').hasMatch(castling) || castling.length > 4) return null;
    var enPassant = -1;
    if (parts[3] != '-') {
      final square = squareIndex(parts[3]);
      if (square == null) return null;
      enPassant = square;
    }
    final halfMoves = parts.length > 4 ? int.tryParse(parts[4]) : 0;
    final fullMoves = parts.length > 5 ? int.tryParse(parts[5]) : 1;
    if (halfMoves == null || fullMoves == null || halfMoves < 0 || fullMoves < 1 || halfMoves > 1000 || fullMoves > 5000) return null;
    if (squares.where((square) => square == 'K').length != 1 || squares.where((square) => square == 'k').length != 1) return null;
    for (var file = 0; file < 8; file++) {
      if (squares[file].toLowerCase() == 'p' || squares[56 + file].toLowerCase() == 'p') return null;
    }
    return ChessPosition(squares, parts[1] == 'w', castling, enPassant, halfMoves, fullMoves);
  }

  String get fen {
    final buffer = StringBuffer();
    for (var rank = 0; rank < 8; rank++) {
      var empty = 0;
      for (var file = 0; file < 8; file++) {
        final piece = squares[rank * 8 + file];
        if (piece.isEmpty) {
          empty++;
        } else {
          if (empty > 0) buffer.write(empty);
          empty = 0;
          buffer.write(piece);
        }
      }
      if (empty > 0) buffer.write(empty);
      if (rank < 7) buffer.write('/');
    }
    return '$buffer ${whiteToMove ? 'w' : 'b'} ${castling.isEmpty ? '-' : castling} ${enPassant < 0 ? '-' : squareName(enPassant)} $halfMoves $fullMoves';
  }

  String get key => fen.split(' ').take(4).join(' ');

  static bool isWhite(String piece) => piece.isNotEmpty && piece == piece.toUpperCase();

  bool _ownPiece(String piece) => piece.isNotEmpty && isWhite(piece) == whiteToMove;

  static const _knight = [(-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1)];
  static const _king = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)];
  static const _diagonals = [(-1, -1), (-1, 1), (1, -1), (1, 1)];
  static const _lines = [(-1, 0), (1, 0), (0, -1), (0, 1)];

  static bool _inside(int rank, int file) => rank >= 0 && rank < 8 && file >= 0 && file < 8;

  bool attacked(int square, bool byWhite) {
    final rank = square ~/ 8;
    final file = square % 8;
    final pawnRank = byWhite ? rank + 1 : rank - 1;
    for (final step in [-1, 1]) {
      if (_inside(pawnRank, file + step) && squares[pawnRank * 8 + file + step] == (byWhite ? 'P' : 'p')) return true;
    }
    for (final (dr, df) in _knight) {
      if (_inside(rank + dr, file + df) && squares[(rank + dr) * 8 + file + df] == (byWhite ? 'N' : 'n')) return true;
    }
    for (final (dr, df) in _king) {
      if (_inside(rank + dr, file + df) && squares[(rank + dr) * 8 + file + df] == (byWhite ? 'K' : 'k')) return true;
    }
    bool sliding(List<(int, int)> directions, String first, String second) {
      for (final (dr, df) in directions) {
        var r = rank + dr;
        var f = file + df;
        while (_inside(r, f)) {
          final piece = squares[r * 8 + f];
          if (piece.isNotEmpty) {
            final kind = piece.toUpperCase();
            if (isWhite(piece) == byWhite && (kind == first || kind == second)) return true;
            break;
          }
          r += dr;
          f += df;
        }
      }
      return false;
    }

    return sliding(_diagonals, 'B', 'Q') || sliding(_lines, 'R', 'Q');
  }

  int _kingOf(bool white) => squares.indexOf(white ? 'K' : 'k');

  bool get inCheck => attacked(_kingOf(whiteToMove), !whiteToMove);

  List<ChessMove> _pseudoMoves() {
    final moves = <ChessMove>[];
    for (var square = 0; square < 64; square++) {
      final piece = squares[square];
      if (!_ownPiece(piece)) continue;
      final rank = square ~/ 8;
      final file = square % 8;
      void add(int to) => moves.add(ChessMove(square, to));
      switch (piece.toUpperCase()) {
        case 'P':
          final direction = whiteToMove ? -1 : 1;
          final start = whiteToMove ? 6 : 1;
          final last = whiteToMove ? 0 : 7;
          final next = rank + direction;
          if (next < 0 || next > 7) break;
          void pawn(int to) {
            if (to ~/ 8 == last) {
              for (final promotion in ['q', 'r', 'b', 'n']) {
                moves.add(ChessMove(square, to, promotion));
              }
            } else {
              add(to);
            }
          }

          if (squares[next * 8 + file].isEmpty) {
            pawn(next * 8 + file);
            if (rank == start && squares[(rank + 2 * direction) * 8 + file].isEmpty) add((rank + 2 * direction) * 8 + file);
          }
          for (final step in [-1, 1]) {
            final target = file + step;
            if (target < 0 || target > 7) continue;
            final to = next * 8 + target;
            if (squares[to].isNotEmpty && isWhite(squares[to]) != whiteToMove) pawn(to);
            if (to == enPassant && squares[to].isEmpty) add(to);
          }
        case 'N' || 'K':
          for (final (dr, df) in piece.toUpperCase() == 'N' ? _knight : _king) {
            if (!_inside(rank + dr, file + df)) continue;
            final target = squares[(rank + dr) * 8 + file + df];
            if (target.isEmpty || isWhite(target) != whiteToMove) add((rank + dr) * 8 + file + df);
          }
          if (piece.toUpperCase() == 'K') _castles(square, rank, file, add);
        default:
          final kind = piece.toUpperCase();
          final directions = kind == 'B'
              ? _diagonals
              : kind == 'R'
              ? _lines
              : _king;
          for (final (dr, df) in directions) {
            var r = rank + dr;
            var f = file + df;
            while (_inside(r, f)) {
              final target = squares[r * 8 + f];
              if (target.isEmpty) {
                add(r * 8 + f);
              } else {
                if (isWhite(target) != whiteToMove) add(r * 8 + f);
                break;
              }
              r += dr;
              f += df;
            }
          }
      }
    }
    return moves;
  }

  void _castles(int square, int rank, int file, void Function(int) add) {
    final home = whiteToMove ? 7 : 0;
    if (rank != home || file != 4 || attacked(square, !whiteToMove)) return;
    final base = home * 8;
    final rook = whiteToMove ? 'R' : 'r';
    if (castling.contains(whiteToMove ? 'K' : 'k') &&
        squares[base + 5].isEmpty &&
        squares[base + 6].isEmpty &&
        squares[base + 7] == rook &&
        !attacked(base + 5, !whiteToMove) &&
        !attacked(base + 6, !whiteToMove)) {
      add(base + 6);
    }
    if (castling.contains(whiteToMove ? 'Q' : 'q') &&
        squares[base + 1].isEmpty &&
        squares[base + 2].isEmpty &&
        squares[base + 3].isEmpty &&
        squares[base] == rook &&
        !attacked(base + 3, !whiteToMove) &&
        !attacked(base + 2, !whiteToMove)) {
      add(base + 2);
    }
  }

  ChessPosition _apply(ChessMove move) {
    final next = List<String>.of(squares);
    final piece = next[move.from];
    final captured = next[move.to];
    final pawn = piece.toUpperCase() == 'P';
    next[move.to] = piece;
    next[move.from] = '';
    var enPassantTarget = -1;
    if (pawn) {
      if (move.to == enPassant && captured.isEmpty && move.from % 8 != move.to % 8) next[whiteToMove ? move.to + 8 : move.to - 8] = '';
      if ((move.to - move.from).abs() == 16) enPassantTarget = (move.from + move.to) ~/ 2;
      if (move.promotion.isNotEmpty) next[move.to] = whiteToMove ? move.promotion.toUpperCase() : move.promotion;
    }
    if (piece.toUpperCase() == 'K' && (move.to - move.from).abs() == 2) {
      if (move.to > move.from) {
        next[move.from + 1] = next[move.from + 3];
        next[move.from + 3] = '';
      } else {
        next[move.from - 1] = next[move.from - 4];
        next[move.from - 4] = '';
      }
    }
    var rights = castling;
    void drop(String right) => rights = rights.replaceAll(right, '');
    if (piece == 'K') {
      drop('K');
      drop('Q');
    }
    if (piece == 'k') {
      drop('k');
      drop('q');
    }
    for (final square in [move.from, move.to]) {
      if (square == 63) drop('K');
      if (square == 56) drop('Q');
      if (square == 7) drop('k');
      if (square == 0) drop('q');
    }
    return ChessPosition(next, !whiteToMove, rights, enPassantTarget, pawn || captured.isNotEmpty ? 0 : halfMoves + 1, whiteToMove ? fullMoves : fullMoves + 1);
  }

  List<ChessMove> legalMoves() {
    final legal = <ChessMove>[];
    for (final move in _pseudoMoves()) {
      final after = _apply(move);
      if (!after.attacked(after._kingOf(whiteToMove), !whiteToMove)) legal.add(move);
    }
    return legal;
  }

  ChessPosition? play(ChessMove move) => legalMoves().contains(move) ? _apply(move) : null;

  bool get insufficientMaterial {
    final pieces = [
      for (final piece in squares)
        if (piece.isNotEmpty && piece.toUpperCase() != 'K') piece.toUpperCase(),
    ];
    if (pieces.isEmpty) return true;
    if (pieces.length == 1 && (pieces.first == 'B' || pieces.first == 'N')) return true;
    if (pieces.every((piece) => piece == 'B')) {
      final colors = <int>{
        for (var square = 0; square < 64; square++)
          if (squares[square].toUpperCase() == 'B') (square ~/ 8 + square % 8) % 2,
      };
      return colors.length == 1;
    }
    return false;
  }

  ChessOutcome outcome({int repetitions = 1}) {
    if (legalMoves().isEmpty) return inCheck ? ChessOutcome.checkmate : ChessOutcome.stalemate;
    if (insufficientMaterial) return ChessOutcome.insufficientMaterial;
    if (halfMoves >= 100) return ChessOutcome.fiftyMoves;
    if (repetitions >= 3) return ChessOutcome.repetition;
    return ChessOutcome.playing;
  }
}

int perft(ChessPosition position, int depth) {
  if (depth == 0) return 1;
  final moves = position.legalMoves();
  if (depth == 1) return moves.length;
  var total = 0;
  for (final move in moves) {
    total += perft(position._apply(move), depth - 1);
  }
  return total;
}
