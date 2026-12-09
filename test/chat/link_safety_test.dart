import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/chat/widgets/link_safety.dart';

void main() {
  group('safeAddress', () {
    test('accepts https URL', () {
      final uri = safeAddress('https://example.com/path?q=1');
      expect(uri, isNotNull);
      expect(uri!.host, 'example.com');
    });

    test('accepts http URL', () {
      final uri = safeAddress('http://example.com');
      expect(uri, isNotNull);
      expect(uri!.scheme, 'http');
    });

    test('accepts bare domain with known TLD', () {
      final uri = safeAddress('example.com');
      expect(uri, isNotNull);
      expect(uri!.scheme, 'https');
    });

    test('accepts www prefix', () {
      final uri = safeAddress('www.example.com');
      expect(uri, isNotNull);
      expect(uri!.host, 'www.example.com');
    });

    test('rejects empty string', () {
      expect(safeAddress(''), isNull);
    });

    test('rejects whitespace', () {
      expect(safeAddress('hello world'), isNull);
    });

    test('rejects non-http scheme', () {
      expect(safeAddress('ftp://example.com'), isNull);
    });

    test('rejects host without dot (not localhost)', () {
      expect(safeAddress('https://localhost'), isNotNull);
      expect(safeAddress('https://intranet'), isNull);
    });

    test('accepts localhost', () {
      expect(safeAddress('https://localhost:3000'), isNotNull);
    });

    test('rejects host ending with dot', () {
      expect(safeAddress('https://example.com.'), isNull);
    });

    test('rejects URL with user info', () {
      expect(safeAddress('https://user:pass@example.com'), isNull);
    });

    test('rejects overly long URL', () {
      final long = 'https://example.com/${'a' * 2100}';
      expect(safeAddress(long), isNull);
    });

    test('rejects control characters', () {
      expect(safeAddress('https://exa\u0000mple.com'), isNull);
    });
  });

  group('findLinks', () {
    test('finds https URL in text', () {
      final links = findLinks('check https://example.com out');
      expect(links, hasLength(1));
      expect(links.first.uri.host, 'example.com');
      expect(links.first.start, 6);
      expect(links.first.end, 25);
    });

    test('finds bare domain with known TLD', () {
      final links = findLinks('visit example.com today');
      expect(links, hasLength(1));
      expect(links.first.uri.host, 'example.com');
    });

    test('does not match unknown TLD without scheme', () {
      final links = findLinks('visit example.foo today');
      expect(links, isEmpty);
    });

    test('finds www URL', () {
      final links = findLinks('go to www.example.com now');
      expect(links, hasLength(1));
      expect(links.first.uri.host, 'www.example.com');
    });

    test('strips trailing punctuation', () {
      final links = findLinks('see https://example.com.');
      expect(links, hasLength(1));
      expect(links.first.originalTextIn('see https://example.com.'), 'https://example.com');
    });

    test('finds multiple links', () {
      final links = findLinks('https://a.com and https://b.org');
      expect(links, hasLength(2));
    });

    test('returns empty for no links', () {
      expect(findLinks('no links here'), isEmpty);
    });

    test('originalTextIn returns the matched text', () {
      final links = findLinks('check https://example.com out');
      expect(links.first.originalTextIn('check https://example.com out'), 'https://example.com');
    });
  });

  group('suspiciousAddress', () {
    test('detects punycode domain', () {
      expect(suspiciousAddress(Uri.parse('https://xn--examlpe.com')), isTrue);
    });

    test('detects non-ASCII domain', () {
      expect(suspiciousAddress(Uri.parse('https://exämple.com')), isTrue);
    });

    test('plain ASCII domain is not suspicious', () {
      expect(suspiciousAddress(Uri.parse('https://example.com')), isFalse);
    });
  });

  group('domainToShow', () {
    test('strips www prefix', () {
      expect(domainToShow(Uri.parse('https://www.example.com')), 'example.com');
    });

    test('keeps domain without www', () {
      expect(domainToShow(Uri.parse('https://example.com')), 'example.com');
    });
  });
}
