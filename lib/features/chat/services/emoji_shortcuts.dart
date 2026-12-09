import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_emoji/flutter_emoji.dart';

class EmojiCandidate {
  const EmojiCandidate({required this.name, required this.emoji});

  final String name;
  final String emoji;
}

class EmojiShortcuts {
  EmojiShortcuts._();

  static final _parser = EmojiParser();
  static final _shortcutRegex = RegExp(r':([a-zA-Z0-9_+-]+):');
  static final _openColonRegex = RegExp(r':([a-zA-Z0-9_+-]{2,})$');

  static final Map<String, String> _allEmojis = () {
    try {
      final raw = jsonDecode(EmojiParser.JSON_EMOJI) as Map;
      return raw.cast<String, String>();
    } catch (_) {
      return const <String, String>{};
    }
  }();

  static TextEditingValue process(TextEditingValue value) {
    var text = value.text;
    if (!text.contains(':')) return value;

    final matches = _shortcutRegex.allMatches(text).toList();
    if (matches.isEmpty) return value;

    var currentOffset = value.selection.baseOffset;
    var changed = false;

    for (final match in matches.reversed) {
      final shortcut = match.group(0)!;
      final emojiObj = _parser.get(shortcut);

      if (emojiObj.code != shortcut && emojiObj != Emoji.None && emojiObj.code.isNotEmpty) {
        final emojiChar = emojiObj.code;
        text = text.replaceRange(match.start, match.end, emojiChar);
        changed = true;

        if (currentOffset >= match.end) {
          currentOffset = currentOffset - shortcut.length + emojiChar.length;
        } else if (currentOffset > match.start && currentOffset < match.end) {
          currentOffset = match.start + emojiChar.length;
        }
      }
    }

    if (!changed) return value;

    final clampedOffset = currentOffset.clamp(0, text.length);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: clampedOffset),
    );
  }

  static List<EmojiCandidate> findCandidates(TextEditingValue value, {int maxResults = 8}) {
    final text = value.text;
    final offset = value.selection.baseOffset;
    if (offset <= 0 || offset > text.length) return const [];

    final prefix = text.substring(0, offset);
    final match = _openColonRegex.firstMatch(prefix);
    if (match == null) return const [];

    final query = match.group(1)!.toLowerCase();
    final results = <EmojiCandidate>[];

    for (final entry in _allEmojis.entries) {
      if (entry.key.toLowerCase().startsWith(query)) {
        results.add(EmojiCandidate(name: entry.key, emoji: entry.value));
        if (results.length >= maxResults) break;
      }
    }

    if (results.length < maxResults) {
      for (final entry in _allEmojis.entries) {
        if (!entry.key.toLowerCase().startsWith(query) && entry.key.toLowerCase().contains(query)) {
          results.add(EmojiCandidate(name: entry.key, emoji: entry.value));
          if (results.length >= maxResults) break;
        }
      }
    }

    return results;
  }

  static TextEditingValue applyCandidate(TextEditingValue value, EmojiCandidate candidate) {
    final text = value.text;
    final offset = value.selection.baseOffset;
    if (offset <= 0 || offset > text.length) return value;

    final prefix = text.substring(0, offset);
    final match = _openColonRegex.firstMatch(prefix);
    if (match == null) return value;

    final start = match.start;
    final end = offset;
    final replacement = candidate.emoji;
    final newText = text.replaceRange(start, end, replacement);
    final newOffset = (start + replacement.length).clamp(0, newText.length);

    return TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newOffset),
    );
  }
}
