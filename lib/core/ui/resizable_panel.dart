import 'package:flutter/material.dart';

import '../i18n/translations.dart';
import '../theme.dart';

class ResizablePanel extends StatefulWidget {
  const ResizablePanel({
    super.key,
    required this.id,
    required this.child,
    required this.initialWidth,
    required this.onWidthChanged,
    this.defaultWidth = 300,
    this.minWidth = 240,
    this.maxWidth = 520,
  });

  final String id;
  final Widget child;
  final double initialWidth;
  final ValueChanged<double> onWidthChanged;
  final double defaultWidth;
  final double minWidth;
  final double maxWidth;

  @override
  State<ResizablePanel> createState() => _ResizablePanelState();
}

class _ResizablePanelState extends State<ResizablePanel> {
  late double _width = widget.initialWidth.clamp(widget.minWidth, widget.maxWidth);
  bool _dragging = false;

  void _commit(double value) {
    setState(() => _width = value.clamp(widget.minWidth, widget.maxWidth));
    widget.onWidthChanged(_width);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _width,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(child: widget.child),
          Positioned(
            top: 0,
            bottom: 0,
            right: -3,
            width: 8,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              child: GestureDetector(
                key: ValueKey('resize_${widget.id}'),
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (_) => setState(() => _dragging = true),
                onHorizontalDragUpdate: (details) => setState(() => _width = (_width + details.delta.dx).clamp(widget.minWidth, widget.maxWidth)),
                onHorizontalDragEnd: (_) {
                  _dragging = false;
                  _commit(_width);
                },
                onDoubleTap: () => _commit(widget.defaultWidth),
                child: Semantics(
                  label: tx(
                    en: 'Resize panel (drag; double-tap resets)',
                    pt: 'Redimensionar menu (arraste; toque duplo restaura)',
                    es: 'Cambiar tamaño (arrastra; doble toque restaura)',
                  ),
                  child: Center(child: Container(width: 2, color: _dragging ? AppColors.neonCyan : Colors.transparent)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
