import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../games/word_game.dart';
import 'activity_boards.dart';

Future<void> showWordSolo(BuildContext context) => showDialog<void>(context: context, builder: (_) => const WordSoloDialog());

class WordSoloDialog extends StatefulWidget {
  const WordSoloDialog({super.key});

  @override
  State<WordSoloDialog> createState() => _WordSoloDialogState();
}

class _WordSoloDialogState extends State<WordSoloDialog> {
  late String _language = wordLanguages.contains(I18n.instance.current) ? I18n.instance.current : 'en';
  final Map<String, List<String>> _guesses = {};
  final int _day = dayNumber(DateTime.now());

  String get _answer => wordOfTheDay(_language, _day) ?? wordsFor(_language).first;

  Future<bool> _guess(String word) async {
    final normal = normalizeGuess(word);
    if (normal == null) return false;
    setState(() => (_guesses[_language] ??= []).add(normal));
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Dialog(
      key: const ValueKey('word_solo'),
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.all(12),
      child: SizedBox(
        width: width < 520 ? width - 24 : 480,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.abc_rounded, color: Color(0xFF538D4E)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tx(en: 'Word of the day', pt: 'Termo do dia', es: 'Palabra del día'),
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
                spacing: 8,
                children: [
                  for (final language in wordLanguages)
                    ChoiceChip(
                      key: ValueKey('word_solo_$language'),
                      label: Text(language.toUpperCase()),
                      selected: _language == language,
                      selectedColor: AppColors.neonCyan.withValues(alpha: 0.25),
                      onSelected: (_) => setState(() => _language = language),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              WordBoard(
                key: ValueKey('word_solo_board_$_language'),
                state: const {'players': <String, dynamic>{}},
                me: '',
                guesses: _guesses[_language] ?? const [],
                answer: _answer,
                onGuess: _guess,
                names: (_) => '',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
