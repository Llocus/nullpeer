import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../games/sudoku.dart';

const sudokuColor = Color(0xFF7C6CF2);
const _savedKey = 'activities.sudoku';

Future<void> showSudokuSolo(BuildContext context) => showDialog<void>(context: context, builder: (_) => const SudokuDialog());

String sudokuLevelName(SudokuLevel level) => switch (level) {
  SudokuLevel.easy => tx(en: 'Easy', pt: 'Fácil', es: 'Fácil'),
  SudokuLevel.medium => tx(en: 'Medium', pt: 'Médio', es: 'Medio'),
  SudokuLevel.hard => tx(en: 'Hard', pt: 'Difícil', es: 'Difícil'),
  SudokuLevel.expert => tx(en: 'Expert', pt: 'Especialista', es: 'Experto'),
};

String _clock(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

SudokuPuzzle _generate(SudokuLevel level) => SudokuPuzzle.generate(level);

class SudokuDialog extends StatefulWidget {
  const SudokuDialog({super.key});

  @override
  State<SudokuDialog> createState() => _SudokuDialogState();
}

class _SudokuDialogState extends State<SudokuDialog> with WidgetsBindingObserver {
  final _focus = FocusNode();
  SudokuGame? _game;
  SudokuLevel _level = SudokuLevel.easy;
  int? _selected;
  bool _notes = false;
  bool _loading = true;
  bool _active = true;
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    unawaited(_restore());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer?.cancel();
    unawaited(_save());
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!_active) unawaited(_save());
  }

  void _tick() {
    final game = _game;
    if (game == null || game.solved || !_active || _loading) return;
    setState(() => game.seconds++);
    if (game.seconds % 15 == 0) unawaited(_save());
  }

  Future<void> _restore() async {
    final raw = (await SharedPreferences.getInstance()).getString(_savedKey);
    SudokuGame? saved;
    if (raw != null) {
      try {
        saved = SudokuGame.fromJson(jsonDecode(raw));
      } on FormatException {
        saved = null;
      }
    }
    if (!mounted) return;
    if (saved == null || saved.solved) {
      await _start(saved?.puzzle.level ?? SudokuLevel.easy);
      return;
    }
    setState(() {
      _game = saved;
      _level = saved!.puzzle.level;
      _loading = false;
    });
    _focus.requestFocus();
  }

  Future<void> _save() async {
    final game = _game;
    if (game == null) return;
    await (await SharedPreferences.getInstance()).setString(_savedKey, jsonEncode(game.toJson()));
  }

  Future<void> _start(SudokuLevel level) async {
    setState(() {
      _level = level;
      _loading = true;
      _selected = null;
      _notes = false;
    });
    final puzzle = await compute(_generate, level);
    if (!mounted) return;
    setState(() {
      _game = SudokuGame(puzzle);
      _loading = false;
    });
    unawaited(_save());
    _focus.requestFocus();
  }

  Future<void> _chooseLevel(SudokuLevel level) async {
    final game = _game;
    if (_loading) return;
    if (game != null && game.started && !game.solved) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const ValueKey('sudoku_confirm_new'),
          backgroundColor: AppColors.surfaceElevated,
          title: Text(tx(en: 'Start a new game?', pt: 'Começar um novo jogo?', es: '¿Empezar un juego nuevo?')),
          content: Text(tx(en: 'The current game will be lost.', pt: 'O jogo atual será perdido.', es: 'Se perderá el juego actual.')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
            ),
            FilledButton(
              key: const ValueKey('sudoku_confirm_new_yes'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tx(en: 'New game', pt: 'Novo jogo', es: 'Juego nuevo')),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await _start(level);
  }

  void _change(bool Function(SudokuGame game) action) {
    final game = _game;
    if (game == null || _loading) return;
    if (!action(game)) return;
    setState(() {});
    unawaited(_save());
    if (game.solved) HapticFeedback.mediumImpact();
  }

  void _digit(int digit) {
    final cell = _selected;
    if (cell == null) return;
    _change((game) => _notes ? game.toggleNote(cell, digit) : game.enter(cell, digit));
  }

  void _erase() {
    final cell = _selected;
    if (cell != null) _change((game) => game.erase(cell));
  }

  void _hint() => _change((game) {
    final cell = game.hint(_selected);
    if (cell == null) return false;
    _selected = cell;
    return true;
  });

  void _move(int rows, int columns) {
    final cell = _selected ?? 40;
    final row = (sudokuRow(cell) + rows) % 9;
    final column = (sudokuColumn(cell) + columns) % 9;
    setState(() => _selected = row * 9 + column);
  }

  static final _digitKeys = {
    for (var digit = 1; digit <= 9; digit++) ...{
      LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + digit - 1): digit,
      LogicalKeyboardKey(LogicalKeyboardKey.numpad1.keyId + digit - 1): digit,
    },
  };

  KeyEventResult _keyboard(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final digit = _digitKeys[key];
    if (digit != null) {
      _digit(digit);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _move(-1, 0);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      _move(1, 0);
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      _move(0, -1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _move(0, 1);
    } else if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.digit0) {
      _erase();
    } else if (key == LogicalKeyboardKey.keyZ && HardwareKeyboard.instance.isControlPressed) {
      _change((game) => game.undo());
    } else if (key == LogicalKeyboardKey.keyN) {
      setState(() => _notes = !_notes);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Color? _cellBackground(SudokuGame game, int cell) {
    final selected = _selected;
    if (selected == null) return null;
    if (cell == selected) return AppColors.neonCyan.withValues(alpha: 0.32);
    final value = game.values[selected];
    if (value != 0 && game.values[cell] == value) return AppColors.neonCyan.withValues(alpha: 0.16);
    if (sudokuPeers(cell, selected)) return AppColors.textPrimary.withValues(alpha: 0.06);
    return null;
  }

  Widget _cell(SudokuGame game, int cell) {
    final value = game.values[cell];
    final row = sudokuRow(cell);
    final column = sudokuColumn(cell);
    final thick = BorderSide(color: AppColors.ink(0.54), width: 1.6);
    final thin = BorderSide(color: AppColors.ink(0.12), width: 0.6);
    return GestureDetector(
      key: ValueKey('sudoku_cell_$cell'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() => _selected = cell);
        _focus.requestFocus();
      },
      child: Container(
        decoration: BoxDecoration(
          color: _cellBackground(game, cell),
          border: Border(
            right: column == 8 ? BorderSide.none : (column % 3 == 2 ? thick : thin),
            bottom: row == 8 ? BorderSide.none : (row % 3 == 2 ? thick : thin),
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.maxWidth;
            if (value != 0) {
              return Center(
                child: Text(
                  '$value',
                  style: TextStyle(
                    fontSize: size * 0.58,
                    height: 1,
                    fontWeight: game.isGiven(cell) ? FontWeight.w700 : FontWeight.w500,
                    color: game.isWrong(cell)
                        ? AppColors.neonRed
                        : game.isGiven(cell)
                        ? AppColors.textPrimary
                        : AppColors.neonCyan,
                  ),
                ),
              );
            }
            if (game.notes[cell] == 0) return const SizedBox.expand();
            return GridView.count(
              crossAxisCount: 3,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.all(size * 0.04),
              children: [
                for (var digit = 1; digit <= 9; digit++)
                  Center(
                    child: Text(
                      game.hasNote(cell, digit) ? '$digit' : '',
                      style: TextStyle(fontSize: size * 0.24, height: 1, color: AppColors.textSecondary),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _board(SudokuGame game, double side) => _square(
    side,
    Container(
      key: const ValueKey('sudoku_board'),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        border: Border.all(color: AppColors.ink(0.7), width: 2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        children: [
          for (var row = 0; row < 9; row++)
            Expanded(
              child: Row(children: [for (var column = 0; column < 9; column++) Expanded(child: _cell(game, row * 9 + column))]),
            ),
        ],
      ),
    ),
  );

  Widget _square(double side, Widget child) => Center(
    child: SizedBox(width: side, height: side, child: child),
  );

  Widget _tool(String id, IconData icon, String label, VoidCallback? onPressed, {bool on = false}) => Expanded(
    child: TextButton(
      key: ValueKey('sudoku_$id'),
      style: TextButton.styleFrom(
        foregroundColor: on ? AppColors.neonCyan : AppColors.ink(0.7),
        backgroundColor: on ? AppColors.neonCyan.withValues(alpha: 0.12) : null,
        padding: const EdgeInsets.symmetric(vertical: 6),
      ),
      onPressed: onPressed,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20),
          const SizedBox(height: 2),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
        ],
      ),
    ),
  );

  Widget _pad(SudokuGame game) => Row(
    children: [
      for (var digit = 1; digit <= 9; digit++)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Builder(
              builder: (context) {
                final left = 9 - game.placed(digit);
                return TextButton(
                  key: ValueKey('sudoku_digit_$digit'),
                  style: TextButton.styleFrom(
                    backgroundColor: AppColors.textPrimary.withValues(alpha: 0.06),
                    foregroundColor: _notes ? AppColors.textSecondary : AppColors.neonCyan,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                  ),
                  onPressed: left <= 0 || game.solved ? null : () => _digit(digit),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('$digit', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, height: 1.1)),
                      Text(left <= 0 ? '' : '$left', style: TextStyle(fontSize: 9, color: AppColors.textMuted)),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
    ],
  );

  Widget _solved(SudokuGame game) => Container(
    key: const ValueKey('sudoku_solved'),
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: AppColors.neonGreen.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
    child: Column(
      children: [
        Text(
          tx(en: 'Solved!', pt: 'Resolvido!', es: '¡Resuelto!'),
          style: const TextStyle(color: AppColors.neonGreen, fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          '${sudokuLevelName(game.puzzle.level)} · ${_clock(game.seconds)} · '
          '${tx(en: 'Mistakes', pt: 'Erros', es: 'Errores')}: ${game.mistakes} · '
          '${tx(en: 'Hints', pt: 'Dicas', es: 'Pistas')}: ${game.hints}',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.ink(0.7), fontSize: 12),
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: const ValueKey('sudoku_play_again'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: Colors.black),
          onPressed: () => _start(game.puzzle.level),
          child: Text(tx(en: 'New game', pt: 'Novo jogo', es: 'Juego nuevo')),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final game = _game;
    final width = size.width < 544 ? size.width - 24 : 520.0;
    final side = min(width - 28, max(240.0, size.height - 330));
    return Dialog(
      key: const ValueKey('sudoku_solo'),
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.all(12),
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _keyboard,
        child: SizedBox(
          width: width,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.grid_on_rounded, color: sudokuColor),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Sudoku',
                        style: TextStyle(color: AppColors.textPrimary, fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                      icon: Icon(Icons.close, color: AppColors.ink(0.7)),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final level in SudokuLevel.values)
                      ChoiceChip(
                        key: ValueKey('sudoku_level_${level.name}'),
                        label: Text(sudokuLevelName(level)),
                        selected: _level == level,
                        selectedColor: sudokuColor.withValues(alpha: 0.3),
                        onSelected: (_) => _chooseLevel(level),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (game == null || _loading)
                  _square(
                    side,
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(color: sudokuColor),
                          const SizedBox(height: 12),
                          Text(
                            tx(en: 'Creating the puzzle...', pt: 'Criando o desafio...', es: 'Creando el desafío...'),
                            style: TextStyle(color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${tx(en: 'Mistakes', pt: 'Erros', es: 'Errores')}: ${game.mistakes}',
                          key: const ValueKey('sudoku_mistakes'),
                          style: TextStyle(color: game.mistakes > 0 ? AppColors.neonRed : AppColors.textSecondary, fontSize: 12),
                        ),
                      ),
                      Text(
                        _clock(game.seconds),
                        key: const ValueKey('sudoku_clock'),
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _board(game, side),
                  const SizedBox(height: 10),
                  if (game.solved)
                    _solved(game)
                  else ...[
                    Row(
                      children: [
                        _tool(
                          'undo',
                          Icons.undo_rounded,
                          tx(en: 'Undo', pt: 'Desfazer', es: 'Deshacer'),
                          game.canUndo ? () => _change((game) => game.undo()) : null,
                        ),
                        _tool('erase', Icons.backspace_outlined, tx(en: 'Erase', pt: 'Apagar', es: 'Borrar'), _selected == null ? null : _erase),
                        _tool(
                          'notes',
                          _notes ? Icons.edit_rounded : Icons.edit_outlined,
                          _notes ? tx(en: 'Notes on', pt: 'Notas ligadas', es: 'Notas activadas') : tx(en: 'Notes', pt: 'Notas', es: 'Notas'),
                          () => setState(() => _notes = !_notes),
                          on: _notes,
                        ),
                        _tool('hint', Icons.lightbulb_outline_rounded, tx(en: 'Hint', pt: 'Dica', es: 'Pista'), _hint),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _pad(game),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
