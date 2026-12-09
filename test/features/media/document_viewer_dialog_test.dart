import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/media/utils/docx_reader.dart';
import 'package:nullpeer/features/media/widgets/document_viewer_dialog.dart';

Uint8List buildDocx(String documentXml) {
  final archive = Archive();
  archive.add(ArchiveFile.string('word/document.xml', documentXml));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('readDocx', () {
    test('returns null for empty bytes', () {
      expect(readDocx(Uint8List(0)), isNull);
    });

    test('returns null for non-zip data', () {
      expect(readDocx(Uint8List.fromList([1, 2, 3, 4])), isNull);
    });

    test('parses paragraphs from a docx', () {
      final bytes = buildDocx(
        '<w:p><w:r><w:t>Hello</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>World</w:t></w:r></w:p>',
      );
      final doc = readDocx(bytes);
      expect(doc, isNotNull);
      expect(doc!.paragraphs, ['Hello', 'World']);
      expect(doc.truncated, isFalse);
    });

    test('handles tabs and line breaks', () {
      final bytes = buildDocx(
        '<w:p><w:r><w:t>A</w:t></w:r><w:tab/><w:r><w:t>B</w:t></w:r>'
        '<w:br/><w:r><w:t>C</w:t></w:r></w:p>',
      );
      final doc = readDocx(bytes)!;
      expect(doc.paragraphs, ['A\tB\nC']);
    });

    test('unescapes XML entities', () {
      final bytes = buildDocx('<w:p><w:r><w:t>&amp; &lt;tag&gt;</w:t></w:r></w:p>');
      final doc = readDocx(bytes)!;
      expect(doc.paragraphs, ['& <tag>']);
    });

    test('truncates at max paragraphs', () {
      final xml = List.generate(20001, (i) => '<w:p><w:r><w:t>P$i</w:t></w:r></w:p>').join();
      final doc = readDocx(buildDocx(xml))!;
      expect(doc.truncated, isTrue);
      expect(doc.paragraphs.length, 20000);
    });

    test('removes trailing empty paragraphs', () {
      final bytes = buildDocx('<w:p><w:r><w:t>Text</w:t></w:r></w:p><w:p></w:p><w:p></w:p>');
      final doc = readDocx(bytes)!;
      expect(doc.paragraphs, ['Text']);
    });

    test('returns null when document.xml is missing', () {
      final archive = Archive();
      archive.add(ArchiveFile.string('other.txt', 'hi'));
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
      expect(readDocx(zipBytes), isNull);
    });
  });

  group('isPdfByName / isWordByName', () {
    test('detects pdf', () {
      expect(isPdfByName('doc.pdf'), isTrue);
      expect(isPdfByName('doc.PDF'), isTrue);
      expect(isPdfByName('doc.docx'), isFalse);
    });

    test('detects docx', () {
      expect(isWordByName('doc.docx'), isTrue);
      expect(isWordByName('doc.DOCX'), isTrue);
      expect(isWordByName('doc.pdf'), isFalse);
    });
  });
}
