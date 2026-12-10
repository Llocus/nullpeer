import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../chat/providers/chat_providers.dart';
import '../services/ephemeral_timer_service.dart';

class EphemeralSettingsDialog extends StatelessWidget {
  final EphemeralDuration? current;
  final ValueChanged<EphemeralDuration?> onSelect;

  const EphemeralSettingsDialog({super.key, required this.current, required this.onSelect});

  static Future<void> show(BuildContext context, {required EphemeralDuration? current, required ValueChanged<EphemeralDuration?> onSelect}) => showDialog<void>(
    context: context,
    builder: (_) => EphemeralSettingsDialog(current: current, onSelect: onSelect),
  );

  static Future<void> showForConversation(BuildContext context, WidgetRef ref, String conversationId) async {
    final seconds = ref.read(chatControllerProvider).ephemeralTimers[conversationId];
    EphemeralDuration? current;
    if (seconds != null && seconds > 0) {
      if (seconds <= 3600) {
        current = EphemeralDuration.oneHour;
      } else if (seconds <= 86400) {
        current = EphemeralDuration.twentyFourHours;
      } else {
        current = EphemeralDuration.sevenDays;
      }
    }
    await show(
      context,
      current: current,
      onSelect: (selected) {
        ref.read(chatControllerProvider.notifier).setEphemeralTimer(conversationId, selected?.duration.inSeconds);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.dialogBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.ink(0.12), width: 0.8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.timer_outlined, color: AppColors.neonCyan, size: 22),
                const SizedBox(width: 10),
                Text(
                  tx(en: 'Disappearing Messages', pt: 'Mensagens Temporárias', es: 'Mensajes Temporales'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
                const Spacer(),
                IconButton(
                  tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                  icon: Icon(Icons.close_rounded, color: AppColors.ink(0.7), size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              tx(
                en: 'New messages in this conversation will disappear after the selected duration.',
                pt: 'Novas mensagens nesta conversa desaparecerão após o período escolhido.',
                es: 'Los nuevos mensajes en esta conversación desaparecerán después del tiempo seleccionado.',
              ),
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(height: 20),
            _Option(
              label: tx(en: 'Off', pt: 'Desativado', es: 'Desactivado'),
              selected: current == null,
              onTap: () {
                onSelect(null);
                Navigator.pop(context);
              },
            ),
            _Option(
              label: tx(en: '1 hour', pt: '1 hora', es: '1 hora'),
              selected: current == EphemeralDuration.oneHour,
              onTap: () {
                onSelect(EphemeralDuration.oneHour);
                Navigator.pop(context);
              },
            ),
            _Option(
              label: tx(en: '24 hours', pt: '24 horas', es: '24 horas'),
              selected: current == EphemeralDuration.twentyFourHours,
              onTap: () {
                onSelect(EphemeralDuration.twentyFourHours);
                Navigator.pop(context);
              },
            ),
            _Option(
              label: tx(en: '7 days', pt: '7 dias', es: '7 días'),
              selected: current == EphemeralDuration.sevenDays,
              onTap: () {
                onSelect(EphemeralDuration.sevenDays);
                Navigator.pop(context);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _Option({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.neonCyan.withValues(alpha: 0.15) : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? AppColors.neonCyan : AppColors.ink(0.38), size: 20),
              const SizedBox(width: 12),
              Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  color: selected ? AppColors.textPrimary : AppColors.textSecondary,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
