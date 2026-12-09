import 'checkers.dart';
import 'chess.dart';
import 'word_game.dart';

enum ActivityType { ticTacToe, chess, checkers, word, whiteboard }

ActivityType? activityTypeOf(Object? name) => ActivityType.values.asNameMap()[name];

const maxHistory = 800;
const maxWordPlayers = 12;
const maxStrokes = 300;
const maxStrokePoints = 400;
const _idLength = 80;

typedef GameState = Map<String, dynamic>;

bool _validPlayer(Object? value) => value is String && value.length <= _idLength;

bool _validResult(GameState state) =>
    const {'', 'w', 'b', 'd'}.contains(state['winner']) && state['reason'] is String && (state['reason'] as String).length < 24;

GameState? initialState(ActivityType type, String host, {Map<String, dynamic> options = const {}, DateTime? now}) => switch (type) {
  ActivityType.ticTacToe => {'board': '.........', 'white': host, 'black': '', 'next': 'w', 'winner': '', 'reason': ''},
  ActivityType.chess => {
    'fen': ChessPosition.initialFen,
    'white': host,
    'black': '',
    'moves': <String>[],
    'keys': [ChessPosition.initial().key],
    'winner': '',
    'reason': '',
  },
  ActivityType.checkers => {
    'board': CheckersPosition.initial().board,
    'next': 'w',
    'quiet': 0,
    'white': host,
    'black': '',
    'moves': <String>[],
    'winner': '',
    'reason': '',
  },
  ActivityType.word => () {
    final language = options['language'];
    final day = options['day'] ?? dayNumber(now ?? DateTime.now());
    if (language is! String || !wordLanguages.contains(language) || day is! int || dayIndex(day) == null) return null;
    return <String, dynamic>{'language': language, 'day': day, 'players': <String, dynamic>{}};
  }(),
  ActivityType.whiteboard => {'strokes': <dynamic>[]},
};

bool myTurn(ActivityType type, GameState state, String me) {
  if (state['winner'] != '' && type != ActivityType.word && type != ActivityType.whiteboard) return false;
  final white = state['white'];
  final black = state['black'];
  bool turnOf(bool whiteMoves) => whiteMoves ? white == me : (black == me || (black == '' && white != me));
  return switch (type) {
    ActivityType.ticTacToe => turnOf(state['next'] == 'w'),
    ActivityType.chess => turnOf((ChessPosition.parse(state['fen'] as String)?.whiteToMove) ?? false),
    ActivityType.checkers => turnOf(state['next'] == 'w'),
    ActivityType.word || ActivityType.whiteboard => true,
  };
}

GameState? applyAction(ActivityType type, GameState state, String who, Map<String, dynamic> action) => switch (type) {
  ActivityType.ticTacToe => _ticTacToe(state, who, action),
  ActivityType.chess => _chess(state, who, action),
  ActivityType.checkers => _checkers(state, who, action),
  ActivityType.word => _word(state, who, action),
  ActivityType.whiteboard => _whiteboard(state, who, action),
};

bool saneState(ActivityType type, Object? value) {
  if (value is! Map<String, dynamic>) return false;
  final state = value;
  switch (type) {
    case ActivityType.ticTacToe:
      final board = state['board'];
      return board is String &&
          RegExp(r'^[.xo]{9}$').hasMatch(board) &&
          _validPlayer(state['white']) &&
          _validPlayer(state['black']) &&
          const {'w', 'b'}.contains(state['next']) &&
          _validResult(state);
    case ActivityType.chess:
      final fen = state['fen'];
      final moves = state['moves'];
      final keys = state['keys'];
      return fen is String &&
          fen.length <= 100 &&
          ChessPosition.parse(fen) != null &&
          _validPlayer(state['white']) &&
          _validPlayer(state['black']) &&
          moves is List &&
          moves.length <= maxHistory &&
          moves.every((move) => move is String && ChessMove.parse(move) != null) &&
          keys is List &&
          keys.length <= maxHistory + 1 &&
          keys.every((key) => key is String && key.length <= 100) &&
          _validResult(state);
    case ActivityType.checkers:
      final board = state['board'];
      final quiet = state['quiet'];
      final moves = state['moves'];
      return board is String &&
          CheckersPosition.parse(board) != null &&
          const {'w', 'b'}.contains(state['next']) &&
          quiet is int &&
          quiet >= 0 &&
          quiet <= 1000 &&
          _validPlayer(state['white']) &&
          _validPlayer(state['black']) &&
          moves is List &&
          moves.length <= maxHistory &&
          moves.every((move) => move is String && move.length <= 120 && CheckersMove.parse(move) != null) &&
          _validResult(state);
    case ActivityType.word:
      final players = state['players'];
      if (!wordLanguages.contains(state['language']) || state['day'] is! int || dayIndex(state['day'] as int) == null) return false;
      if (players is! Map || players.length > maxWordPlayers) return false;
      for (final entry in players.entries) {
        final player = entry.value;
        if (!_validPlayer(entry.key) || player is! Map) return false;
        final patterns = player['patterns'];
        if (patterns is! List || patterns.length > wordAttempts || patterns.any((pattern) => pattern is! String || marksOf(pattern) == null)) return false;
        if (!const {'', 'won', 'lost'}.contains(player['done'])) return false;
      }
      return true;
    case ActivityType.whiteboard:
      final strokes = state['strokes'];
      return strokes is List && strokes.length <= maxStrokes && strokes.every(_validStroke);
  }
}

bool _validStroke(Object? stroke) {
  if (stroke is! Map) return false;
  final points = stroke['points'];
  final color = stroke['color'];
  final width = stroke['width'];
  return points is List &&
      points.length >= 2 &&
      points.length <= maxStrokePoints * 2 &&
      points.length.isEven &&
      points.every((point) => point is num && point >= 0 && point <= 1) &&
      color is int &&
      width is num &&
      width > 0 &&
      width <= 40 &&
      _validPlayer(stroke['by']);
}

(String, String)? _claim(GameState state, String who, bool whiteMoves) {
  final white = state['white'] as String;
  var black = state['black'] as String;
  if (!whiteMoves && black.isEmpty && who != white) black = who;
  if (who != (whiteMoves ? white : black)) return null;
  return (white, black);
}

GameState? _resignOrRestart(GameState state, String who, Map<String, dynamic> action, GameState Function(String white) fresh) {
  final white = state['white'] as String;
  final black = state['black'] as String;
  final finished = state['winner'] != '';
  switch (action['t']) {
    case 'resign':
      if (finished || black.isEmpty || (who != white && who != black)) return null;
      return {...state, 'winner': who == white ? 'b' : 'w', 'reason': 'resign'};
    case 'restart':
      if (!finished || (who != white && who != black)) return null;
      return fresh(black.isEmpty ? white : black)..['black'] = black.isEmpty ? '' : white;
  }
  return null;
}

const _lines = [
  [0, 1, 2],
  [3, 4, 5],
  [6, 7, 8],
  [0, 3, 6],
  [1, 4, 7],
  [2, 5, 8],
  [0, 4, 8],
  [2, 4, 6],
];

GameState? _ticTacToe(GameState state, String who, Map<String, dynamic> action) {
  if (action['t'] != 'play') {
    return _resignOrRestart(state, who, action, (white) => initialState(ActivityType.ticTacToe, white)!);
  }
  final cell = action['cell'];
  final board = (state['board'] as String).split('');
  if (state['winner'] != '' || cell is! int || cell < 0 || cell > 8 || board[cell] != '.') return null;
  final whiteMoves = state['next'] == 'w';
  final players = _claim(state, who, whiteMoves);
  if (players == null) return null;
  board[cell] = whiteMoves ? 'x' : 'o';
  var winner = '';
  var reason = '';
  for (final line in _lines) {
    if (board[line[0]] != '.' && board[line[0]] == board[line[1]] && board[line[1]] == board[line[2]]) {
      winner = board[line[0]] == 'x' ? 'w' : 'b';
      reason = 'line';
    }
  }
  if (winner.isEmpty && !board.contains('.')) {
    winner = 'd';
    reason = 'full';
  }
  return {...state, 'board': board.join(), 'black': players.$2, 'next': whiteMoves ? 'b' : 'w', 'winner': winner, 'reason': reason};
}

GameState? _chess(GameState state, String who, Map<String, dynamic> action) {
  if (action['t'] != 'play') return _resignOrRestart(state, who, action, (white) => initialState(ActivityType.chess, white)!);
  final position = ChessPosition.parse(state['fen'] as String);
  final move = action['move'] is String ? ChessMove.parse(action['move'] as String) : null;
  if (state['winner'] != '' || position == null || move == null) return null;
  final players = _claim(state, who, position.whiteToMove);
  if (players == null) return null;
  final next = position.play(move);
  if (next == null) return null;
  final moves = [...(state['moves'] as List).cast<String>(), move.uci];
  final keys = [...(state['keys'] as List).cast<String>(), next.key];
  if (moves.length > maxHistory) return null;
  final repetitions = keys.where((key) => key == next.key).length;
  final (winner, reason) = switch (next.outcome(repetitions: repetitions)) {
    ChessOutcome.playing => ('', ''),
    ChessOutcome.checkmate => (position.whiteToMove ? 'w' : 'b', 'checkmate'),
    ChessOutcome.stalemate => ('d', 'stalemate'),
    ChessOutcome.insufficientMaterial => ('d', 'material'),
    ChessOutcome.fiftyMoves => ('d', 'fifty'),
    ChessOutcome.repetition => ('d', 'repetition'),
  };
  return {...state, 'fen': next.fen, 'black': players.$2, 'moves': moves, 'keys': keys, 'winner': winner, 'reason': reason};
}

GameState? _checkers(GameState state, String who, Map<String, dynamic> action) {
  if (action['t'] != 'play') return _resignOrRestart(state, who, action, (white) => initialState(ActivityType.checkers, white)!);
  final position = CheckersPosition.parse(state['board'] as String, whiteToMove: state['next'] == 'w', quietMoves: state['quiet'] as int);
  final move = action['move'] is String ? CheckersMove.parse(action['move'] as String) : null;
  if (state['winner'] != '' || position == null || move == null) return null;
  final players = _claim(state, who, position.whiteToMove);
  if (players == null) return null;
  final next = position.play(move);
  if (next == null) return null;
  final moves = [...(state['moves'] as List).cast<String>(), move.text];
  if (moves.length > maxHistory) return null;
  final (winner, reason) = switch (next.outcome) {
    CheckersOutcome.playing => ('', ''),
    CheckersOutcome.whiteWins => ('w', 'no_moves'),
    CheckersOutcome.blackWins => ('b', 'no_moves'),
    CheckersOutcome.draw => ('d', 'quiet'),
  };
  return {
    ...state,
    'board': next.board,
    'next': next.whiteToMove ? 'w' : 'b',
    'quiet': next.quietMoves,
    'black': players.$2,
    'moves': moves,
    'winner': winner,
    'reason': reason,
  };
}

GameState? _word(GameState state, String who, Map<String, dynamic> action) {
  final pattern = action['pattern'];
  if (action['t'] != 'pattern' || pattern is! String || marksOf(pattern) == null) return null;
  final players = Map<String, dynamic>.from(state['players'] as Map);
  final current = players[who] is Map ? Map<String, dynamic>.from(players[who] as Map) : <String, dynamic>{'patterns': <String>[], 'done': ''};
  final patterns = (current['patterns'] as List).cast<String>();
  if (current['done'] != '' || patterns.length >= wordAttempts) return null;
  if (!players.containsKey(who) && players.length >= maxWordPlayers) return null;
  final next = [...patterns, pattern];
  players[who] = {
    'patterns': next,
    'done': pattern == '22222'
        ? 'won'
        : next.length >= wordAttempts
        ? 'lost'
        : '',
  };
  return {...state, 'players': players};
}

GameState? _whiteboard(GameState state, String who, Map<String, dynamic> action) {
  final strokes = List<dynamic>.of(state['strokes'] as List);
  switch (action['t']) {
    case 'stroke':
      final stroke = {'points': action['points'], 'color': action['color'], 'width': action['width'], 'by': who};
      if (!_validStroke(stroke)) return null;
      strokes.add(stroke);
      if (strokes.length > maxStrokes) strokes.removeRange(0, strokes.length - maxStrokes);
      return {'strokes': strokes};
    case 'undo':
      final index = strokes.lastIndexWhere((stroke) => stroke is Map && stroke['by'] == who);
      if (index < 0) return null;
      strokes.removeAt(index);
      return {'strokes': strokes};
    case 'clear':
      return {'strokes': <dynamic>[]};
  }
  return null;
}
