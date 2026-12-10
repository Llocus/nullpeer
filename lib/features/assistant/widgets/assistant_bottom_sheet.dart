library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme.dart';

import '../../../core/i18n/translations.dart';
import '../services/action_catalog.dart';
import '../services/device_capabilities.dart';
import '../services/intent_parser.dart';

class AssistantBottomSheet extends StatefulWidget {
  final AppGates app;
  final DeviceCapabilities capabilities;
  final List<ModelEvaluation> evaluations;
  final Map<String, ({String name, int sizeMb})> transcription;
  final Future<void> Function(AssistantAction a)? onApplied;
  final Future<void> Function(AssistantAction a)? onUndone;
  const AssistantBottomSheet({
    super.key,
    required this.app,
    required this.capabilities,
    required this.evaluations,
    this.transcription = const {},
    this.onApplied,
    this.onUndone,
  });
  static Future<void> show(
    BuildContext context, {
    required AppGates app,
    required DeviceCapabilities capabilities,
    required List<ModelEvaluation> evaluations,
    Map<String, ({String name, int sizeMb})> transcription = const {},
    Future<void> Function(AssistantAction a)? onApplied,
    Future<void> Function(AssistantAction a)? onUndone,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AssistantBottomSheet(
      app: app,
      capabilities: capabilities,
      evaluations: evaluations,
      transcription: transcription,
      onApplied: onApplied,
      onUndone: onUndone,
    ),
  );
  @override
  State<AssistantBottomSheet> createState() => _AssistantBottomSheetState();
}

class _AssistantBottomSheetState extends State<AssistantBottomSheet> {
  final _controller = TextEditingController();
  AssistantAction? _action;
  bool _busy = false;
  bool _applied = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _applied = false;
    });
    final actions = parseIntent(_controller.text, widget.app, transcription: widget.transcription);
    if (!mounted) return;
    setState(() {
      _action = actions.isEmpty ? null : actions.first;
      _busy = false;
    });
  }

  Future<void> _apply() async {
    final a = _action;
    if (a == null) return;
    await a.apply();
    await widget.onApplied?.call(a);
    if (mounted) setState(() => _applied = true);
  }

  Future<void> _undo() async {
    final a = _action;
    if (a == null || !a.canUndo) return;
    await a.undo();
    await widget.onUndone?.call(a);
    if (mounted) setState(() => _applied = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.capabilities;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.ink(0.24), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.auto_awesome, color: Color(0xFF00E5FF)),
                  const SizedBox(width: 8),
                  Text(
                    tx(en: 'Assistant', pt: 'Assistente', es: 'Asistente'),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  Text(
                    c.measured
                        ? tx(en: '${c.ramTotalMb} MB RAM', pt: '${c.ramTotalMb} MB de RAM', es: '${c.ramTotalMb} MB de RAM')
                        : tx(en: 'memory not measured', pt: 'memória não medida', es: 'memoria no medida'),
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      autofocus: true,
                      onSubmitted: (_) => _run(),
                      decoration: InputDecoration(
                        hintText: tx(en: 'e.g. "make the text bigger"', pt: 'ex.: "aumente o texto"', es: 'ej.: "haz el texto más grande"'),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: AppColors.border),
                        ),
                        filled: true,
                        fillColor: AppColors.background,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    onPressed: _busy ? null : _run,
                    icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
                  ),
                ],
              ),
              if (_action != null) ...[const SizedBox(height: 12), _ActionCard(action: _action!, applied: _applied, onApply: _apply, onUndo: _undo)],
              const SizedBox(height: 16),
              Text(
                tx(en: 'Models for this device', pt: 'Modelos para este aparelho', es: 'Modelos para este dispositivo'),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              for (final e in widget.evaluations) _ModelRow(evaluation: e),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  final AssistantAction action;
  final bool applied;
  final VoidCallback onApply;
  final VoidCallback onUndo;
  const _ActionCard({required this.action, required this.applied, required this.onApply, required this.onUndo});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(action.summary, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton.icon(
                onPressed: onApply,
                icon: const Icon(Icons.check, size: 18),
                label: Text(tx(en: 'Apply', pt: 'Aplicar', es: 'Aplicar')),
              ),
              if (action.canUndo) ...[
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: applied ? onUndo : null,
                  child: Text(tx(en: 'Undo', pt: 'Desfazer', es: 'Deshacer')),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ModelRow extends StatelessWidget {
  final ModelEvaluation evaluation;
  const _ModelRow({required this.evaluation});
  @override
  Widget build(BuildContext context) {
    final e = evaluation;
    final (color, label) = switch (e.aptitude) {
      Aptitude.recommended => (Colors.greenAccent, tx(en: 'recommended', pt: 'recomendado', es: 'recomendado')),
      Aptitude.heavy => (Colors.orangeAccent, tx(en: 'heavy', pt: 'pesado', es: 'pesado')),
      Aptitude.doesNotFit => (Colors.redAccent, tx(en: 'does not fit', pt: 'não cabe', es: 'no cabe')),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.model.name, style: const TextStyle(fontSize: 14)),
                Text(e.reason, style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
