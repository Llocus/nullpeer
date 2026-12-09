import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../services/sticker_image_processor.dart';

enum StickerEditorTool { cutout, crop, outline, text }

Future<Uint8List?> showStickerEditorDialog(BuildContext context, {required Uint8List imageBytes}) => showDialog<Uint8List>(
  context: context,
  barrierDismissible: false,
  builder: (_) => StickerEditorDialog(imageBytes: imageBytes),
);

class StickerEditorDialog extends StatefulWidget {
  final Uint8List imageBytes;

  const StickerEditorDialog({super.key, required this.imageBytes});

  @override
  State<StickerEditorDialog> createState() => _StickerEditorDialogState();
}

class _StickerEditorDialogState extends State<StickerEditorDialog> {
  img.Image? _originalImage;
  img.Image? _currentImage;

  final List<img.Image> _undoStack = [];
  final List<img.Image> _redoStack = [];

  StickerEditorTool _activeTool = StickerEditorTool.cutout;
  final double _tolerance = 0.22;
  bool _withOutline = true;
  final int _outlineWidth = 6;
  final Color _outlineColor = Colors.white;

  String _memeText = '';
  final Color _textColor = const Color(0xFFFFEB3B);
  final TextEditingController _textController = TextEditingController();

  Rect _cropRect = const Rect.fromLTWH(0.05, 0.05, 0.90, 0.90);

  bool _processing = false;
  Uint8List? _previewPngBytes;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _loadImage() async {
    setState(() => _processing = true);
    try {
      final decoded = img.decodeImage(widget.imageBytes);
      if (decoded != null) {
        final resized = StickerImageProcessor.resizeToStickerDimensions(decoded, maxDim: 512);
        _originalImage = resized;
        _currentImage = img.Image.from(resized);
        await _updatePreview();
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  void _pushHistory() {
    if (_currentImage != null) {
      _undoStack.add(img.Image.from(_currentImage!));
      if (_undoStack.length > 10) _undoStack.removeAt(0);
      _redoStack.clear();
    }
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    if (_currentImage != null) _redoStack.add(img.Image.from(_currentImage!));
    setState(() => _currentImage = _undoStack.removeLast());
    _updatePreview();
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    if (_currentImage != null) _undoStack.add(img.Image.from(_currentImage!));
    setState(() => _currentImage = _redoStack.removeLast());
    _updatePreview();
  }

  Future<void> _updatePreview() async {
    final cur = _currentImage;
    if (cur == null) return;
    try {
      final bytes = await StickerImageProcessor.renderFinalStickerWithText(
        processedImage: cur,
        withOutline: _withOutline,
        outlineWidth: _outlineWidth,
        outlineColor: _outlineColor,
        memeText: _memeText.isEmpty ? null : _memeText,
        textColor: _textColor,
      );
      if (mounted) setState(() => _previewPngBytes = bytes);
    } catch (_) {}
  }

  void _applyAutoCutout() {
    final cur = _currentImage;
    if (cur == null) return;
    _pushHistory();
    setState(() => _processing = true);
    final processed = StickerImageProcessor.removeBackgroundAuto(cur, tolerance: _tolerance);
    setState(() {
      _currentImage = processed;
      _processing = false;
    });
    _updatePreview();
  }

  void _resetToOriginal() {
    final orig = _originalImage;
    if (orig == null) return;
    _pushHistory();
    setState(() => _currentImage = img.Image.from(orig));
    _updatePreview();
  }

  void _applyCrop() {
    final cur = _currentImage;
    if (cur == null) return;
    _pushHistory();
    final x = (_cropRect.left * cur.width).round();
    final y = (_cropRect.top * cur.height).round();
    final w = (_cropRect.width * cur.width).round();
    final h = (_cropRect.height * cur.height).round();

    final cropped = StickerImageProcessor.cropImage(cur, x, y, w, h);
    setState(() {
      _currentImage = cropped;
      _cropRect = const Rect.fromLTWH(0.05, 0.05, 0.90, 0.90);
    });
    _updatePreview();
  }

  Future<void> _save() async {
    final cur = _currentImage;
    if (cur == null) return;
    setState(() => _processing = true);
    try {
      final finalBytes = await StickerImageProcessor.renderFinalStickerWithText(
        processedImage: cur,
        withOutline: _withOutline,
        outlineWidth: _outlineWidth,
        outlineColor: _outlineColor,
        memeText: _memeText.isEmpty ? null : _memeText,
        textColor: _textColor,
      );
      if (mounted) Navigator.pop(context, finalBytes);
    } catch (_) {
      if (mounted) setState(() => _processing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.mainBackground,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Colors.white12, width: 0.8),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 680),
        child: Column(
          children: [
            _buildTopBar(),
            Expanded(child: _buildCanvasArea()),
            _buildToolControls(),
            _buildBottomBar(),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.white10)),
      ),
      child: Row(
        children: [
          const Icon(Icons.auto_awesome, color: AppColors.neonCyan, size: 20),
          const SizedBox(width: 8),
          Text(
            tx(en: 'Sticker Editor', pt: 'Editor de Figurinhas', es: 'Editor de Stickers'),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const Spacer(),
          IconButton(
            tooltip: tx(en: 'Undo', pt: 'Desfazer', es: 'Deshacer'),
            icon: const Icon(Icons.undo_rounded, size: 20),
            color: _undoStack.isNotEmpty ? Colors.white : Colors.white24,
            onPressed: _undoStack.isNotEmpty ? _undo : null,
          ),
          IconButton(
            tooltip: tx(en: 'Redo', pt: 'Refazer', es: 'Rehacer'),
            icon: const Icon(Icons.redo_rounded, size: 20),
            color: _redoStack.isNotEmpty ? Colors.white : Colors.white24,
            onPressed: _redoStack.isNotEmpty ? _redo : null,
          ),
          IconButton(
            tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
            icon: const Icon(Icons.close_rounded, size: 20, color: Colors.white70),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvasArea() {
    final preview = _previewPngBytes;
    return Container(
      margin: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          alignment: Alignment.center,
          children: [
            const _CheckerboardBackground(),
            if (_processing)
              const CircularProgressIndicator(color: AppColors.neonCyan)
            else if (preview != null)
              Image.memory(preview, fit: BoxFit.contain)
            else
              Text(
                tx(en: 'Loading image...', pt: 'Carregando imagem...', es: 'Cargando imagen...'),
                style: const TextStyle(color: AppColors.textMuted),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolControls() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              _toolTab(
                StickerEditorTool.cutout,
                Icons.auto_fix_high_rounded,
                tx(en: 'Cutout', pt: 'Recortar', es: 'Recortar'),
                key: const ValueKey('sticker_tool_cutout'),
              ),
              _toolTab(
                StickerEditorTool.crop,
                Icons.crop_rounded,
                tx(en: 'Crop', pt: 'Cortar', es: 'Cortar'),
                key: const ValueKey('sticker_tool_crop'),
              ),
              _toolTab(
                StickerEditorTool.outline,
                Icons.border_outer_rounded,
                tx(en: 'Outline', pt: 'Borda', es: 'Borde'),
                key: const ValueKey('sticker_tool_outline'),
              ),
              _toolTab(
                StickerEditorTool.text,
                Icons.title_rounded,
                tx(en: 'Text', pt: 'Texto', es: 'Texto'),
                key: const ValueKey('sticker_tool_text'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _toolOptionsPanel(),
        ],
      ),
    );
  }

  Widget _toolTab(StickerEditorTool tool, IconData icon, String label, {Key? key}) {
    final active = _activeTool == tool;
    return InkWell(
      key: key,
      onTap: () => setState(() => _activeTool = tool),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppColors.neonCyan.withValues(alpha: 0.15) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? AppColors.neonCyan : Colors.transparent, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: active ? AppColors.neonCyan : Colors.white70),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(color: active ? AppColors.neonCyan : Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolOptionsPanel() {
    return switch (_activeTool) {
      StickerEditorTool.cutout => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FilledButton.tonalIcon(
            key: const ValueKey('sticker_auto_cutout'),
            icon: const Icon(Icons.auto_awesome, size: 16),
            label: Text(tx(en: 'Remove background', pt: 'Remover fundo', es: 'Quitar fondo')),
            onPressed: _applyAutoCutout,
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: _resetToOriginal,
            child: Text(tx(en: 'Reset', pt: 'Restaurar', es: 'Restaurar')),
          ),
        ],
      ),
      StickerEditorTool.crop => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FilledButton.tonalIcon(
            key: const ValueKey('sticker_apply_crop'),
            icon: const Icon(Icons.check, size: 16),
            label: Text(tx(en: 'Apply crop', pt: 'Aplicar corte', es: 'Aplicar recorte')),
            onPressed: _applyCrop,
          ),
        ],
      ),
      StickerEditorTool.outline => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FilterChip(
            key: const ValueKey('sticker_outline_toggle'),
            selected: _withOutline,
            label: Text(tx(en: 'White die-cut outline', pt: 'Borda branca de figurinha', es: 'Borde blanco de sticker')),
            onSelected: (val) {
              setState(() => _withOutline = val);
              _updatePreview();
            },
          ),
        ],
      ),
      StickerEditorTool.text => Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('sticker_text_field'),
              controller: _textController,
              style: const TextStyle(color: Colors.white, fontSize: 14),
              decoration: InputDecoration(
                hintText: tx(en: 'Meme caption...', pt: 'Legenda da figurinha...', es: 'Texto del sticker...'),
                hintStyle: const TextStyle(color: AppColors.textMuted),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onChanged: (val) {
                setState(() => _memeText = val);
                _updatePreview();
              },
            ),
          ),
        ],
      ),
    };
  }

  Widget _buildBottomBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Colors.white10)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            key: const ValueKey('sticker_cancel'),
            onPressed: () => Navigator.pop(context),
            child: Text(
              tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
              style: const TextStyle(color: Colors.white70),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            key: const ValueKey('sticker_save_button'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: AppColors.mainBackground),
            icon: const Icon(Icons.save_rounded, size: 18),
            label: Text(
              tx(en: 'Save sticker', pt: 'Salvar figurinha', es: 'Guardar sticker'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            onPressed: _processing || _currentImage == null ? null : _save,
          ),
        ],
      ),
    );
  }
}

class _CheckerboardBackground extends StatelessWidget {
  const _CheckerboardBackground();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size.infinite, painter: _CheckerboardPainter());
  }
}

class _CheckerboardPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const square = 14.0;
    final paint1 = Paint()..color = const Color(0xFF1E2630);
    final paint2 = Paint()..color = const Color(0xFF161D26);

    for (var y = 0.0; y < size.height; y += square) {
      for (var x = 0.0; x < size.width; x += square) {
        final useFirst = ((x / square).floor() + (y / square).floor()) % 2 == 0;
        canvas.drawRect(Rect.fromLTWH(x, y, square, square), useFirst ? paint1 : paint2);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
