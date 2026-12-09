import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/files/file_export.dart';
import 'package:nullpeer/core/theme.dart';
import 'package:nullpeer/features/media/utils/docx_reader.dart';

bool isPdfByName(String name) => name.toLowerCase().endsWith('.pdf');

bool isWordByName(String name) => name.toLowerCase().endsWith('.docx');

Future<bool> openDocumentInApp(BuildContext context, {required String path, required String name}) async {
  if (!File(path).existsSync()) return false;
  final Widget? screen = isPdfByName(name)
      ? PdfViewerScreen(path: path, name: name)
      : isWordByName(name)
      ? WordViewerScreen(path: path, name: name)
      : null;
  if (screen == null) return false;
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  return true;
}

PreferredSizeWidget _bar(BuildContext context, String name) => AppBar(
  backgroundColor: AppColors.sidePanel,
  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
  leading: IconButton(
    key: const ValueKey('documento_fechar'),
    icon: const Icon(Icons.close_rounded),
    tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
    onPressed: () => Navigator.pop(context),
  ),
);

class PdfViewerScreen extends StatelessWidget {
  final String path;
  final String name;
  const PdfViewerScreen({super.key, required this.path, required this.name});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.mainBackground,
      appBar: _bar(context, name),
      body: PdfViewer.file(
        path,
        key: const ValueKey('visualizador_pdf'),
        params: const PdfViewerParams(backgroundColor: Colors.black26),
      ),
    );
  }
}

class WordViewerScreen extends StatefulWidget {
  final String path;
  final String name;
  const WordViewerScreen({super.key, required this.path, required this.name});

  @override
  State<WordViewerScreen> createState() => _WordViewerScreenState();
}

class _WordViewerScreenState extends State<WordViewerScreen> {
  Future<TextDocument?>? _doc;

  @override
  void initState() {
    super.initState();
    _doc = _read();
  }

  Future<TextDocument?> _read() async {
    final bytes = await File(widget.path).readAsBytes();
    return readDocx(bytes);
  }

  Future<void> _saveAs() async {
    if (!File(widget.path).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The file is not downloaded or was moved.')));
      return;
    }
    final mobile = Platform.isAndroid || Platform.isIOS;
    final outputFile = mobile ? null : (await getSaveLocation(suggestedName: widget.name))?.path;
    if (mobile || outputFile != null) {
      try {
        final saved = mobile ? await saveFile(widget.name, await File(widget.path).readAsBytes()) : (await File(widget.path).copy(outputFile!)).path;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved to: $saved'), backgroundColor: Colors.green));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error saving: $e'), backgroundColor: Colors.red));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.mainBackground,
      appBar: AppBar(
        backgroundColor: AppColors.sidePanel,
        title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
        leading: IconButton(
          key: const ValueKey('documento_fechar'),
          icon: const Icon(Icons.close_rounded),
          tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [IconButton(key: const ValueKey('document_save'), icon: const Icon(Icons.save_rounded), tooltip: 'Save as...', onPressed: _saveAs)],
      ),
      body: FutureBuilder<TextDocument?>(
        future: _doc,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = s.data;
          if (d == null) {
            return Center(
              key: const ValueKey('document_error'),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('This Word file could not be opened.', textAlign: TextAlign.center),
              ),
            );
          }
          return ListView.builder(
            key: const ValueKey('word_viewer'),
            padding: const EdgeInsets.all(16),
            itemCount: d.paragraphs.length + 1,
            itemBuilder: (_, i) {
              if (i == d.paragraphs.length) {
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    d.truncated ? 'Very long document: showing only the beginning.' : 'Only the text is shown (no formatting or images).',
                    style: const TextStyle(color: Colors.white38, fontSize: 12),
                  ),
                );
              }
              final p = d.paragraphs[i];
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SelectableText(p.isEmpty ? ' ' : p, style: const TextStyle(fontSize: 15, height: 1.4)),
              );
            },
          );
        },
      ),
    );
  }
}
