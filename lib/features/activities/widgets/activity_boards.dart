import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../games/activity_rules.dart';
import '../games/checkers.dart';
import '../games/chess.dart';
import '../games/word_game.dart';

typedef ActionSender = Future<void> Function(Map<String, dynamic> action);

const _lightSquare = Color(0xFF3A4A55);
const _darkSquare = Color(0xFF1E2A33);

class TicTacToeBoard extends StatelessWidget {
  const TicTacToeBoard({super.key, required this.state, required this.me, required this.onAction});

  final GameState state;
  final String me;
  final ActionSender onAction;

  @override
  Widget build(BuildContext context) {
    final board = state['board'] as String;
    final canPlay = myTurn(ActivityType.ticTacToe, state, me);
    return AspectRatio(
      aspectRatio: 1,
      child: GridView.count(
        crossAxisCount: 3,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        children: [
          for (var cell = 0; cell < 9; cell++)
            Material(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: ValueKey('ttt_$cell'),
                borderRadius: BorderRadius.circular(10),
                onTap: canPlay && board[cell] == '.' ? () => onAction({'t': 'play', 'cell': cell}) : null,
                child: Center(
                  child: Text(switch (board[cell]) {
                    'x' => '✕',
                    'o' => '◯',
                    _ => '',
                  }, style: TextStyle(fontSize: 44, fontWeight: FontWeight.bold, color: board[cell] == 'x' ? AppColors.neonCyan : Colors.orangeAccent)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class ChessBoard extends StatefulWidget {
  const ChessBoard({super.key, required this.state, required this.me, required this.onAction});

  final GameState state;
  final String me;
  final ActionSender onAction;

  @override
  State<ChessBoard> createState() => _ChessBoardState();
}

class _ChessBoardState extends State<ChessBoard> {
  int? _selected;

  static const _glyphs = {'k': '♚', 'q': '♛', 'r': '♜', 'b': '♝', 'n': '♞', 'p': '♟'};

  @override
  void didUpdateWidget(ChessBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state['fen'] != widget.state['fen']) _selected = null;
  }

  Future<void> _tap(ChessPosition position, int square) async {
    final selected = _selected;
    if (selected != null) {
      final options = position.legalMoves().where((move) => move.from == selected && move.to == square).toList();
      if (options.isNotEmpty) {
        var move = options.first;
        if (options.length > 1) {
          final promotion = await _promotion(position.whiteToMove);
          if (promotion == null) return;
          move = options.firstWhere((option) => option.promotion == promotion);
        }
        setState(() => _selected = null);
        await widget.onAction({'t': 'play', 'move': move.uci});
        return;
      }
    }
    final piece = position.squares[square];
    setState(() => _selected = piece.isNotEmpty && ChessPosition.isWhite(piece) == position.whiteToMove ? square : null);
  }

  Future<String?> _promotion(bool white) => showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      backgroundColor: AppColors.surfaceElevated,
      title: Text(tx(en: 'Promote to', pt: 'Promover para', es: 'Promover a')),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final piece in ['q', 'r', 'b', 'n'])
              IconButton(
                key: ValueKey('promote_$piece'),
                onPressed: () => Navigator.pop(dialogContext, piece),
                icon: Text(
                  _glyphs[piece]!,
                  style: TextStyle(fontSize: 36, color: white ? AppColors.textPrimary : Colors.black, shadows: _outline(white)),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  static List<Shadow> _outline(bool white) => [Shadow(color: white ? Colors.black : AppColors.ink(0.7), blurRadius: 2)];

  @override
  Widget build(BuildContext context) {
    final position = ChessPosition.parse(widget.state['fen'] as String) ?? ChessPosition.initial();
    final canPlay = myTurn(ActivityType.chess, widget.state, widget.me);
    final flipped = widget.state['white'] != widget.me;
    final targets = {
      if (_selected != null)
        for (final move in position.legalMoves())
          if (move.from == _selected) move.to,
    };
    final moves = (widget.state['moves'] as List).cast<String>();
    final last = moves.isEmpty ? null : ChessMove.parse(moves.last);
    final checked = position.inCheck ? position.squares.indexOf(position.whiteToMove ? 'K' : 'k') : -1;
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.maxWidth / 8;
          return GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
            itemCount: 64,
            itemBuilder: (context, index) {
              final square = flipped ? 63 - index : index;
              final piece = position.squares[square];
              final dark = (square ~/ 8 + square % 8).isOdd;
              final highlight = square == _selected || square == last?.from || square == last?.to;
              return GestureDetector(
                key: ValueKey('chess_${squareName(square)}'),
                onTap: canPlay ? () => _tap(position, square) : null,
                child: Container(
                  color: square == checked
                      ? Colors.redAccent.withValues(alpha: 0.6)
                      : highlight
                      ? AppColors.neonCyan.withValues(alpha: 0.35)
                      : dark
                      ? _darkSquare
                      : _lightSquare,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (piece.isNotEmpty)
                        Text(
                          _glyphs[piece.toLowerCase()]!,
                          style: TextStyle(
                            fontSize: size * 0.72,
                            height: 1,
                            color: ChessPosition.isWhite(piece) ? AppColors.textPrimary : Colors.black,
                            shadows: _outline(ChessPosition.isWhite(piece)),
                          ),
                        ),
                      if (targets.contains(square))
                        Container(
                          width: size * (piece.isEmpty ? 0.28 : 0.9),
                          height: size * (piece.isEmpty ? 0.28 : 0.9),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: piece.isEmpty ? AppColors.neonCyan.withValues(alpha: 0.6) : null,
                            border: piece.isEmpty ? null : Border.all(color: AppColors.neonCyan, width: 2),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class CheckersBoard extends StatefulWidget {
  const CheckersBoard({super.key, required this.state, required this.me, required this.onAction});

  final GameState state;
  final String me;
  final ActionSender onAction;

  @override
  State<CheckersBoard> createState() => _CheckersBoardState();
}

class _CheckersBoardState extends State<CheckersBoard> {
  int? _selected;

  @override
  void didUpdateWidget(CheckersBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state['board'] != widget.state['board']) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final position =
        CheckersPosition.parse(widget.state['board'] as String, whiteToMove: widget.state['next'] == 'w', quietMoves: widget.state['quiet'] as int) ??
        CheckersPosition.initial();
    final canPlay = myTurn(ActivityType.checkers, widget.state, widget.me);
    final flipped = widget.state['white'] != widget.me;
    final legal = canPlay ? position.legalMoves() : const <CheckersMove>[];
    final movable = {for (final move in legal) move.path.first};
    final targets = {
      for (final move in legal)
        if (move.path.first == _selected) move.path.last: move,
    };
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.maxWidth / 8;
          return GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
            itemCount: 64,
            itemBuilder: (context, index) {
              final square = flipped ? 63 - index : index;
              final piece = position.squares[square];
              final target = targets[square];
              return GestureDetector(
                key: ValueKey('checkers_$square'),
                onTap: !canPlay
                    ? null
                    : target != null
                    ? () => widget.onAction({'t': 'play', 'move': target.text})
                    : () => setState(() => _selected = movable.contains(square) ? square : null),
                child: Container(
                  color: square == _selected
                      ? AppColors.neonCyan.withValues(alpha: 0.35)
                      : darkSquare(square)
                      ? _darkSquare
                      : _lightSquare,
                  alignment: Alignment.center,
                  child: piece.isNotEmpty
                      ? Container(
                          width: size * 0.78,
                          height: size * 0.78,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: CheckersPosition.isWhite(piece) ? const Color(0xFFEDEDED) : const Color(0xFF151515),
                            border: Border.all(
                              color: movable.contains(square) ? AppColors.neonCyan : AppColors.ink(0.24),
                              width: movable.contains(square) ? 2 : 1,
                            ),
                          ),
                          child: CheckersPosition.isKing(piece)
                              ? Icon(Icons.star_rounded, size: size * 0.45, color: CheckersPosition.isWhite(piece) ? Colors.black87 : Colors.amber)
                              : null,
                        )
                      : target != null
                      ? Container(
                          width: size * 0.28,
                          height: size * 0.28,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.neonCyan.withValues(alpha: 0.6)),
                        )
                      : null,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

Color markColor(int mark) => switch (mark) {
  LetterMark.correct => const Color(0xFF2E9E5B),
  LetterMark.present => const Color(0xFFC9A227),
  _ => const Color(0xFF3A3A3C),
};

class WordBoard extends StatefulWidget {
  const WordBoard({super.key, required this.state, required this.me, required this.guesses, required this.answer, required this.onGuess, required this.names});

  final GameState state;
  final String me;
  final List<String> guesses;
  final String answer;
  final Future<bool> Function(String word) onGuess;
  final String Function(String id) names;

  @override
  State<WordBoard> createState() => _WordBoardState();
}

class _WordBoardState extends State<WordBoard> {
  String _typed = '';
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  WordRound get _round {
    final round = WordRound(widget.answer);
    for (final guess in widget.guesses) {
      round.guess(guess);
    }
    return round;
  }

  Future<void> _submit() async {
    if (_typed.length != wordLength || _round.status != WordStatus.playing) return;
    final word = _typed;
    setState(() => _typed = '');
    await widget.onGuess(word);
  }

  void _key(String key) {
    if (_round.status != WordStatus.playing) return;
    setState(() {
      if (key == '⌫') {
        if (_typed.isNotEmpty) _typed = _typed.substring(0, _typed.length - 1);
      } else if (_typed.length < wordLength) {
        _typed += key;
      }
    });
  }

  KeyEventResult _keyboard(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      _submit();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _key('⌫');
      return KeyEventResult.handled;
    }
    final char = event.character == null ? null : normalizeGuess('${event.character}aaaa')?.substring(0, 1);
    if (char != null) {
      _key(char);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final round = _round;
    final keyboard = round.keyboard;
    final players = (widget.state['players'] as Map).cast<String, dynamic>();
    Widget tile(String letter, int? mark) => Container(
      margin: const EdgeInsets.all(2),
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: mark == null ? Colors.transparent : markColor(mark),
        border: Border.all(color: mark == null ? AppColors.ink(0.24) : Colors.transparent, width: 2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        letter.toUpperCase(),
        style: TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.bold),
      ),
    );
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _keyboard,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _focus.requestFocus,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var row = 0; row < wordAttempts; row++)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var column = 0; column < wordLength; column++)
                    row < round.guesses.length
                        ? tile(round.guesses[row][column], round.marks[row][column])
                        : row == round.guesses.length && column < _typed.length
                        ? tile(_typed[column], null)
                        : tile('', null),
                ],
              ),
            const SizedBox(height: 8),
            if (round.status != WordStatus.playing)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  round.status == WordStatus.won
                      ? tx(
                          en: 'You got it! ${round.guesses.length}/$wordAttempts',
                          pt: 'Acertou! ${round.guesses.length}/$wordAttempts',
                          es: '¡Acertaste! ${round.guesses.length}/$wordAttempts',
                        )
                      : tx(
                          en: 'The word was ${widget.answer.toUpperCase()}',
                          pt: 'A palavra era ${widget.answer.toUpperCase()}',
                          es: 'La palabra era ${widget.answer.toUpperCase()}',
                        ),
                  style: TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.bold),
                ),
              ),
            for (final row in ['qwertyuiop', 'asdfghjkl', 'zxcvbnm⌫'])
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final key in row.split(''))
                    Padding(
                      padding: const EdgeInsets.all(2),
                      child: Material(
                        color: keyboard[key] == null ? const Color(0xFF565758) : markColor(keyboard[key]!),
                        borderRadius: BorderRadius.circular(4),
                        child: InkWell(
                          key: ValueKey('word_key_$key'),
                          onTap: () => _key(key),
                          child: SizedBox(
                            width: key == '⌫' ? 44 : 28,
                            height: 40,
                            child: Center(
                              child: Text(
                                key.toUpperCase(),
                                style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 6),
            FilledButton(
              key: const ValueKey('word_submit'),
              onPressed: _typed.length == wordLength && round.status == WordStatus.playing ? _submit : null,
              style: FilledButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: Colors.black),
              child: Text(tx(en: 'Guess', pt: 'Chutar', es: 'Adivinar')),
            ),
            if (players.keys.any((id) => id != widget.me)) ...[
              Divider(color: AppColors.border),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  for (final entry in players.entries.where((entry) => entry.key != widget.me))
                    Column(
                      children: [
                        Text(widget.names(entry.key), style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                        const SizedBox(height: 4),
                        for (final pattern in ((entry.value as Map)['patterns'] as List).cast<String>())
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final mark in marksOf(pattern)!) Container(width: 12, height: 12, margin: const EdgeInsets.all(1), color: markColor(mark)),
                            ],
                          ),
                      ],
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class WhiteboardCanvas extends StatefulWidget {
  const WhiteboardCanvas({super.key, required this.state, required this.me, required this.onAction});

  final GameState state;
  final String me;
  final ActionSender onAction;

  @override
  State<WhiteboardCanvas> createState() => _WhiteboardCanvasState();
}

class _WhiteboardCanvasState extends State<WhiteboardCanvas> {
  static final _colors = [Color(0xFF00E5FF), AppColors.textPrimary, Colors.redAccent, Colors.amber, Colors.greenAccent, Colors.purpleAccent];
  final List<double> _points = [];
  Color _color = _colors.first;
  double _width = 4;

  void _add(Offset position, Size size) {
    if (_points.length >= maxStrokePoints * 2) return;
    setState(() => _points.addAll([(position.dx / size.width).clamp(0, 1), (position.dy / size.height).clamp(0, 1)]));
  }

  Future<void> _finish() async {
    if (_points.length < 4) {
      setState(_points.clear);
      return;
    }
    final points = [for (final value in _points) double.parse(value.toStringAsFixed(4))];
    setState(_points.clear);
    await widget.onAction({'t': 'stroke', 'points': points, 'color': _color.toARGB32(), 'width': _width});
  }

  @override
  Widget build(BuildContext context) {
    final strokes = (widget.state['strokes'] as List).cast<Map<dynamic, dynamic>>();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              return GestureDetector(
                key: const ValueKey('whiteboard'),
                onPanStart: (details) => _add(details.localPosition, size),
                onPanUpdate: (details) => _add(details.localPosition, size),
                onPanEnd: (_) => _finish(),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: CustomPaint(
                    painter: _BoardPainter(strokes: strokes, current: List.of(_points), color: _color, width: _width),
                    child: const SizedBox.expand(),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final color in _colors)
              GestureDetector(
                onTap: () => setState(() => _color = color),
                child: Container(
                  width: 26,
                  height: 26,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: _color == color ? AppColors.textPrimary : Colors.transparent, width: 2),
                  ),
                ),
              ),
            Expanded(
              child: Slider(value: _width, min: 2, max: 16, activeColor: AppColors.neonCyan, onChanged: (value) => setState(() => _width = value)),
            ),
            IconButton(
              tooltip: tx(en: 'Undo', pt: 'Desfazer', es: 'Deshacer'),
              icon: Icon(Icons.undo_rounded, color: AppColors.ink(0.7)),
              onPressed: () => widget.onAction({'t': 'undo'}),
            ),
            IconButton(
              tooltip: tx(en: 'Clear', pt: 'Limpar', es: 'Limpiar'),
              icon: Icon(Icons.delete_sweep_outlined, color: AppColors.ink(0.7)),
              onPressed: () => widget.onAction({'t': 'clear'}),
            ),
          ],
        ),
      ],
    );
  }
}

class _BoardPainter extends CustomPainter {
  _BoardPainter({required this.strokes, required this.current, required this.color, required this.width});

  final List<Map<dynamic, dynamic>> strokes;
  final List<double> current;
  final Color color;
  final double width;

  void _draw(Canvas canvas, Size size, List<num> points, Color color, double width) {
    if (points.length < 4) return;
    final path = Path()..moveTo(points[0] * size.width, points[1] * size.height);
    for (var index = 2; index + 1 < points.length; index += 2) {
      path.lineTo(points[index] * size.width, points[index + 1] * size.height);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = width
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF101418));
    for (final stroke in strokes) {
      _draw(canvas, size, (stroke['points'] as List).cast<num>(), Color(stroke['color'] as int), (stroke['width'] as num).toDouble());
    }
    _draw(canvas, size, current, color, width);
  }

  @override
  bool shouldRepaint(_BoardPainter oldDelegate) => true;
}
