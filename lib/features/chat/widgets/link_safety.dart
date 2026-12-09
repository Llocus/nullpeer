class LinkInText {
  final int start;
  final int end;
  final Uri uri;
  const LinkInText(this.start, this.end, this.uri);

  String originalTextIn(String text) => text.substring(start, end);
}

const int maxLinkLength = 2048;

const Set<String> _knownEndings = {
  'com',
  'net',
  'org',
  'edu',
  'gov',
  'br',
  'io',
  'dev',
  'app',
  'me',
  'gg',
  'ly',
  'co',
  'info',
  'tv',
  'xyz',
  'ai',
  'cloud',
  'online',
  'site',
  'pt',
  'es',
  'fr',
  'de',
  'it',
  'uk',
  'us',
  'ar',
  'mx',
  'cl',
  'be',
  'to',
  'cc',
  'ws',
  'sh',
  'so',
  'zip',
  'link',
  'page',
  'tech',
  'store',
};

final RegExp _linkPattern = RegExp(
  r'(?<![\w@./-])(?:(?:https?://[^\s<"]+)|(?:www\.[^\s<"]+)|(?:(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,24}(?::\d{1,5})?(?:[/?#][^\s<"]*)?))',
  caseSensitive: false,
);

String _stripTrailingPunctuation(String s) {
  var t = s;
  while (t.isNotEmpty) {
    final c = t[t.length - 1];
    if ('.,;:!?\'"»…'.contains(c)) {
      t = t.substring(0, t.length - 1);
    } else if (c == ')' && ')'.allMatches(t).length > '('.allMatches(t).length) {
      t = t.substring(0, t.length - 1);
    } else if (c == ']' && ']'.allMatches(t).length > '['.allMatches(t).length) {
      t = t.substring(0, t.length - 1);
    } else {
      break;
    }
  }
  return t;
}

Uri? safeAddress(String raw) {
  final t = raw.trim();
  if (t.isEmpty || t.length > maxLinkLength || RegExp(r'[\s\u0000-\u001f\u007f]').hasMatch(t)) {
    return null;
  }
  final hasScheme = RegExp(r'^[a-z][a-z0-9+.-]*://', caseSensitive: false).hasMatch(t);
  if (!hasScheme && RegExp(r'^[a-z][a-z0-9+.-]*:', caseSensitive: false).hasMatch(t) && !RegExp(r'^[^/?#]*:\d').hasMatch(t)) {
    return null;
  }
  final Uri? u = Uri.tryParse(hasScheme ? t : 'https://$t');
  if (u == null) return null;
  if (u.scheme != 'http' && u.scheme != 'https') return null;
  if (u.host.isEmpty || (!u.host.contains('.') && u.host != 'localhost')) {
    return null;
  }
  if (u.userInfo.isNotEmpty) return null;
  if (u.host.endsWith('.')) return null;
  return u;
}

List<LinkInText> findLinks(String text) {
  final found = <LinkInText>[];
  for (final m in _linkPattern.allMatches(text)) {
    final raw = _stripTrailingPunctuation(m.group(0)!);
    if (raw.isEmpty) continue;
    final noScheme = !RegExp(r'^https?://', caseSensitive: false).hasMatch(raw);
    if (noScheme && !raw.toLowerCase().startsWith('www.')) {
      final host = raw.split(RegExp(r'[/?#:]')).first.toLowerCase();
      if (!_knownEndings.contains(host.split('.').last)) continue;
    }
    final uri = safeAddress(raw);
    if (uri == null) continue;
    found.add(LinkInText(m.start, m.start + raw.length, uri));
  }
  return found;
}

bool suspiciousAddress(Uri uri) {
  final h = uri.host.toLowerCase();
  if (h.contains('xn--')) return true;
  final decoded = Uri.decodeComponent(h);
  return decoded.runes.any((r) => r > 127);
}

String domainToShow(Uri uri) {
  final h = uri.host;
  return h.toLowerCase().startsWith('www.') ? h.substring(4) : h;
}
