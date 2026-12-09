import 'package:nullpeer/features/chat/services/emoji_shortcuts.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EmojiShortcuts', () {
    test('converts :pensive: to emoji', () {
      const initial = TextEditingValue(text: 'Hello :pensive: today', selection: TextSelection.collapsed(offset: 15));

      final result = EmojiShortcuts.process(initial);

      expect(result.text, 'Hello 😔 today');
      expect(result.selection.baseOffset, 8);
    });

    test('converts multiple shortcuts in text', () {
      const initial = TextEditingValue(text: ':smile: and :fire:', selection: TextSelection.collapsed(offset: 18));

      final result = EmojiShortcuts.process(initial);

      expect(result.text, '😄 and 🔥');
    });

    test('ignores text without colons', () {
      const initial = TextEditingValue(text: 'Just plain text', selection: TextSelection.collapsed(offset: 15));

      final result = EmojiShortcuts.process(initial);

      expect(result.text, 'Just plain text');
    });

    test('finds candidates for incomplete shortcut :pen', () {
      const value = TextEditingValue(text: 'Feeling :pen', selection: TextSelection.collapsed(offset: 12));

      final candidates = EmojiShortcuts.findCandidates(value);

      expect(candidates, isNotEmpty);
      expect(candidates.any((c) => c.name == 'pensive' && c.emoji == '😔'), isTrue);
    });

    test('applies candidate to replace open colon query', () {
      const value = TextEditingValue(text: 'Feeling :pen and tired', selection: TextSelection.collapsed(offset: 12));

      const candidate = EmojiCandidate(name: 'pensive', emoji: '😔');
      final result = EmojiShortcuts.applyCandidate(value, candidate);

      expect(result.text, 'Feeling 😔 and tired');
      expect(result.selection.baseOffset, 10);
    });
  });
}
