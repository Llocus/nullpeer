import 'package:flutter/material.dart';

import '../theme.dart';

class HeaderAction extends StatelessWidget {
  const HeaderAction({super.key, required this.onPressed, required this.icon, required this.color, required this.tooltip, this.filled = false});

  final VoidCallback onPressed;
  final IconData icon;
  final Color color;
  final String tooltip;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: filled ? color.withValues(alpha: 0.2) : Colors.transparent, borderRadius: BorderRadius.circular(4)),
          child: Icon(icon, color: color, size: 20),
        ),
      ),
    );
  }
}

class CircleAction extends StatelessWidget {
  const CircleAction({super.key, required this.icon, required this.label, Color? color, this.onTap}) : _color = color;

  final IconData icon;
  final String label;
  final Color? _color;

  Color get color => _color ?? AppColors.textMuted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              mouseCursor: SystemMouseCursors.click,
              customBorder: const CircleBorder(),
              child: Center(
                child: CircleAvatar(
                  backgroundColor: AppColors.border,
                  radius: 18,
                  child: Icon(icon, color: color, size: 18),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 4,
      decoration: BoxDecoration(color: AppColors.ink(0.24), borderRadius: BorderRadius.circular(2)),
    );
  }
}

class SearchBox extends StatelessWidget {
  const SearchBox({super.key, required this.controller, required this.hint, required this.onChanged, this.fieldKey});

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.searchField,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.6), width: 0.8),
      ),
      child: Row(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Icon(Icons.search, color: AppColors.textSecondary, size: 18),
          ),
          Expanded(
            child: TextField(
              key: fieldKey,
              controller: controller,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
              cursorColor: AppColors.neonCyan,
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
              onChanged: onChanged,
            ),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.text.isEmpty
                ? const SizedBox.shrink()
                : InkWell(
                    onTap: () {
                      controller.clear();
                      onChanged('');
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.close, color: AppColors.textMuted, size: 16),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
