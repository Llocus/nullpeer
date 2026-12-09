import 'word_lists.dart';

const wordLength = 5;
const wordAttempts = 6;
const wordLanguages = ['pt', 'en', 'es'];

class LetterMark {
  static const absent = 0;
  static const present = 1;
  static const correct = 2;
}

const _accents = {
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ç': 'c',
  'ñ': 'n',
};

String stripAccents(String value) {
  final buffer = StringBuffer();
  for (final char in value.toLowerCase().split('')) {
    buffer.write(_accents[char] ?? char);
  }
  return buffer.toString();
}

String? normalizeGuess(String value) {
  final normal = stripAccents(value.trim());
  return RegExp(r'^[a-z]{5}$').hasMatch(normal) ? normal : null;
}

List<int> scoreGuess(String guess, String answer) {
  final g = stripAccents(guess);
  final a = stripAccents(answer);
  final marks = List<int>.filled(wordLength, LetterMark.absent);
  final remaining = <String, int>{};
  for (var index = 0; index < wordLength; index++) {
    if (g[index] == a[index]) {
      marks[index] = LetterMark.correct;
    } else {
      remaining[a[index]] = (remaining[a[index]] ?? 0) + 1;
    }
  }
  for (var index = 0; index < wordLength; index++) {
    if (marks[index] == LetterMark.correct) continue;
    final left = remaining[g[index]] ?? 0;
    if (left > 0) {
      marks[index] = LetterMark.present;
      remaining[g[index]] = left - 1;
    }
  }
  return marks;
}

String patternOf(List<int> marks) => marks.join();

List<int>? marksOf(String pattern) => RegExp(r'^[012]{5}$').hasMatch(pattern) ? [for (final char in pattern.split('')) int.parse(char)] : null;

int dayNumber(DateTime date) => date.year * 10000 + date.month * 100 + date.day;

int? dayIndex(int day) {
  final year = day ~/ 10000;
  final month = day ~/ 100 % 100;
  final date = day % 100;
  if (year < 2000 || year > 2200 || month < 1 || month > 12 || date < 1 || date > 31) return null;
  final value = DateTime.utc(year, month, date);
  if (value.month != month || value.day != date) return null;
  return value.difference(DateTime.utc(2024, 1, 1)).inDays;
}

List<String> wordsFor(String language) => switch (language) {
  'pt' => portugueseWords,
  'es' => spanishWords,
  _ => englishWords,
};

List<String> shuffledWords(List<String> words, String seed) {
  final order = List<String>.of(words);
  var state = 2166136261;
  for (final unit in seed.codeUnits) {
    state = ((state ^ unit) * 16777619) & 0x7FFFFFFF;
  }
  int next() {
    state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
    return state >> 8;
  }

  for (var index = order.length - 1; index > 0; index--) {
    final swap = next() % (index + 1);
    final value = order[index];
    order[index] = order[swap];
    order[swap] = value;
  }
  return order;
}

String? wordOfTheDay(String language, int day) {
  final index = dayIndex(day);
  final words = wordsFor(language);
  if (index == null || words.isEmpty || !wordLanguages.contains(language)) return null;
  final order = shuffledWords(words, 'nullpeer-word-$language');
  return order[index % order.length];
}

enum WordStatus { playing, won, lost }

class WordRound {
  WordRound(String answer) : answer = stripAccents(answer);

  final String answer;
  final List<String> guesses = [];
  final List<List<int>> marks = [];

  WordStatus get status {
    if (marks.isNotEmpty && marks.last.every((mark) => mark == LetterMark.correct)) return WordStatus.won;
    return guesses.length >= wordAttempts ? WordStatus.lost : WordStatus.playing;
  }

  List<int>? guess(String value) {
    final normal = normalizeGuess(value);
    if (normal == null || status != WordStatus.playing) return null;
    final result = scoreGuess(normal, answer);
    guesses.add(normal);
    marks.add(result);
    return result;
  }

  Map<String, int> get keyboard {
    final keys = <String, int>{};
    for (var row = 0; row < guesses.length; row++) {
      for (var index = 0; index < wordLength; index++) {
        final letter = guesses[row][index];
        if ((keys[letter] ?? -1) < marks[row][index]) keys[letter] = marks[row][index];
      }
    }
    return keys;
  }

  String summary() {
    final score = switch (status) {
      WordStatus.won => '${guesses.length}/$wordAttempts',
      WordStatus.lost => 'X/$wordAttempts',
      WordStatus.playing => '${guesses.length}/$wordAttempts...',
    };
    return '$score\n${marks.map(squares).join('\n')}';
  }

  static String squares(List<int> marks) => marks
      .map(
        (mark) => mark == LetterMark.correct
            ? '🟩'
            : mark == LetterMark.present
            ? '🟨'
            : '⬛',
      )
      .join();
}
