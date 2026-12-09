import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

const int maxDocxBytes = 25 * 1024 * 1024;
const int maxDocxXmlBytes = 20 * 1024 * 1024;
const int maxDocxParagraphs = 20000;

class TextDocument {
  final List<String> paragraphs;
  final bool truncated;
  const TextDocument(this.paragraphs, {this.truncated = false});
}

TextDocument? readDocx(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > maxDocxBytes) return null;
  try {
    final zip = ZipDecoder().decodeBytes(bytes);
    final entry = zip.findFile('word/document.xml');
    if (entry == null || entry.size > maxDocxXmlBytes) return null;
    final xml = utf8.decode(entry.content as List<int>, allowMalformed: true);
    return _paragraphsFromXml(xml);
  } catch (_) {
    return null;
  }
}

TextDocument _paragraphsFromXml(String xml) {
  final paragraphs = <String>[];
  var truncated = false;
  for (final p in RegExp(r'<w:p[ >].*?</w:p>', dotAll: true).allMatches(xml)) {
    if (paragraphs.length >= maxDocxParagraphs) {
      truncated = true;
      break;
    }
    final buf = StringBuffer();
    for (final m in RegExp(r'<w:t(?: [^>]*)?>(.*?)</w:t>|<w:tab\s*/>|<w:br\s*/>', dotAll: true).allMatches(p.group(0)!)) {
      final text = m.group(1);
      if (text != null) {
        buf.write(_unescape(text));
      } else if (m.group(0)!.startsWith('<w:tab')) {
        buf.write('\t');
      } else {
        buf.write('\n');
      }
    }
    paragraphs.add(buf.toString());
  }
  while (paragraphs.isNotEmpty && paragraphs.last.trim().isEmpty) {
    paragraphs.removeLast();
  }
  return TextDocument(paragraphs, truncated: truncated);
}

String _unescape(String s) => s.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&apos;', "'").replaceAll('&amp;', '&');
