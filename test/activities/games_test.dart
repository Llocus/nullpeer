import 'package:nullpeer/features/activities/games/activity_rules.dart';
import 'package:nullpeer/features/activities/games/checkers.dart';
import 'package:nullpeer/features/activities/games/chess.dart';
import 'package:nullpeer/features/activities/games/word_game.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('chess', () {
    test('move generation matches known perft counts', () {
      final start = ChessPosition.initial();
      expect(perft(start, 1), 20);
      expect(perft(start, 2), 400);
      expect(perft(start, 3), 8902);
      final kiwipete = ChessPosition.parse('r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1')!;
      expect(perft(kiwipete, 1), 48);
      expect(perft(kiwipete, 2), 2039);
      final endgame = ChessPosition.parse('8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1')!;
      expect(perft(endgame, 3), 2812);
    });

    test("fool's mate ends the game and illegal moves are refused", () {
      var state = initialState(ActivityType.chess, 'host')!;
      for (final (who, move) in [('host', 'f2f3'), ('guest', 'e7e5'), ('host', 'g2g4')]) {
        state = applyAction(ActivityType.chess, state, who, {'t': 'play', 'move': move})!;
      }
      expect(applyAction(ActivityType.chess, state, 'host', {'t': 'play', 'move': 'a2a3'}), isNull);
      expect(applyAction(ActivityType.chess, state, 'guest', {'t': 'play', 'move': 'd8d5'}), isNull);
      state = applyAction(ActivityType.chess, state, 'guest', {'t': 'play', 'move': 'd8h4'})!;
      expect(state['winner'], 'b');
      expect(state['reason'], 'checkmate');
      expect(state['black'], 'guest');
      expect(saneState(ActivityType.chess, state), isTrue);
      final rematch = applyAction(ActivityType.chess, state, 'host', {'t': 'restart'})!;
      expect(rematch['white'], 'guest');
      expect(rematch['black'], 'host');
    });

    test('castling, en passant and promotion', () {
      final castle = ChessPosition.parse('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1')!;
      expect(castle.legalMoves(), containsAll([ChessMove.parse('e1g1'), ChessMove.parse('e1c1')]));
      final passant = ChessPosition.parse('4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1')!;
      final after = passant.play(ChessMove.parse('e5d6')!)!;
      expect(after.squares[squareIndex('d5')!], isEmpty);
      final promote = ChessPosition.parse('4k3/P7/8/8/8/8/8/4K3 w - - 0 1')!;
      expect(promote.play(ChessMove.parse('a7a8n')!)!.squares[0], 'N');
    });
  });

  group('checkers', () {
    test('captures are mandatory and the longest sequence wins', () {
      final position = CheckersPosition.parse(
        '........'
        '........'
        '...b.b..'
        '........'
        '.b......'
        'w.......'
        '.....b..'
        '......w.',
      )!;
      final moves = position.legalMoves();
      expect(moves.every((move) => move.capture), isTrue);
      expect(moves.map((move) => move.captured.length).toSet(), {3});
    });

    test('a man that reaches the last row becomes a king', () {
      final position = CheckersPosition.parse(
        '........'
        '..w.....'
        '........'
        '........'
        '........'
        '........'
        '........'
        '....b...',
      )!;
      final next = position.play(CheckersMove.parse('10-1')!)!;
      expect(next.squares[1], 'W');
    });
  });

  test('tic-tac-toe detects a line and a full board', () {
    var state = initialState(ActivityType.ticTacToe, 'host')!;
    for (final (who, cell) in [('host', 0), ('guest', 3), ('host', 1), ('guest', 4)]) {
      state = applyAction(ActivityType.ticTacToe, state, who, {'t': 'play', 'cell': cell})!;
    }
    expect(applyAction(ActivityType.ticTacToe, state, 'guest', {'t': 'play', 'cell': 2}), isNull);
    state = applyAction(ActivityType.ticTacToe, state, 'host', {'t': 'play', 'cell': 2})!;
    expect(state['winner'], 'w');
    expect(myTurn(ActivityType.ticTacToe, state, 'guest'), isFalse);
  });

  group('word game', () {
    test('scores repeated letters like the original game', () {
      expect(patternOf(scoreGuess('salas', 'pasta')), '12010');
      expect(patternOf(scoreGuess('certo', 'certo')), '22222');
      expect(normalizeGuess('Saúde'), 'saude');
      expect(normalizeGuess('abc'), isNull);
    });

    test('everyone gets the same word for the same day and only patterns are shared', () {
      final day = dayNumber(DateTime(2026, 11, 16));
      expect(wordOfTheDay('pt', day), wordOfTheDay('pt', day));
      expect(wordOfTheDay('pt', day), isNot(wordOfTheDay('pt', day + 1)));
      var state = initialState(ActivityType.word, 'host', options: {'language': 'pt', 'day': day})!;
      state = applyAction(ActivityType.word, state, 'guest', {'t': 'pattern', 'pattern': '01200'})!;
      state = applyAction(ActivityType.word, state, 'guest', {'t': 'pattern', 'pattern': '22222'})!;
      expect(((state['players'] as Map)['guest'] as Map)['done'], 'won');
      expect(applyAction(ActivityType.word, state, 'guest', {'t': 'pattern', 'pattern': '22222'}), isNull);
      expect(saneState(ActivityType.word, state), isTrue);
    });
  });

  test('whiteboard keeps valid strokes and undoes only your own', () {
    var state = initialState(ActivityType.whiteboard, 'host')!;
    state = applyAction(ActivityType.whiteboard, state, 'host', {
      't': 'stroke',
      'points': [0.1, 0.1, 0.5, 0.5],
      'color': 0xFF00E5FF,
      'width': 4,
    })!;
    expect(applyAction(ActivityType.whiteboard, state, 'guest', {'t': 'undo'}), isNull);
    expect(
      applyAction(ActivityType.whiteboard, state, 'host', {
        't': 'stroke',
        'points': [2, 2, 3, 3],
        'color': 1,
        'width': 4,
      }),
      isNull,
    );
    expect((applyAction(ActivityType.whiteboard, state, 'host', {'t': 'undo'})!['strokes'] as List), isEmpty);
  });
}
