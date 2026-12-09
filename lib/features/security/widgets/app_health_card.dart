import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../services/app_health_service.dart';

class AppHealthCard extends StatelessWidget {
  const AppHealthCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.sidePanel,
      margin: const EdgeInsets.only(bottom: 16),
      child: ListTile(
        key: const ValueKey('cartao_saude'),
        leading: const Icon(Icons.monitor_heart_outlined, color: AppColors.neonCyan),
        title: Text(
          tx(en: 'App health', pt: 'Saúde do app', es: 'Salud de la app'),
          style: const TextStyle(color: Colors.white),
        ),
        subtitle: Text(
          tx(
            en: 'Shows whether messages are arriving and what the app detected as wrong. Nothing leaves the device.',
            pt: 'Mostra se as mensagens estão chegando e o que o app detectou de errado. Nada sai do aparelho.',
            es: 'Muestra si los mensajes llegan y qué detectó la app como error. Nada sale del dispositivo.',
          ),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right, color: AppColors.textMuted),
        onTap: () => showDialog<void>(context: context, builder: (_) => const AppHealthDialog()),
      ),
    );
  }
}

class AppHealthDialog extends StatelessWidget {
  const AppHealthDialog({super.key});

  String _label(String key) => switch (key) {
    'enviadas' => tx(en: 'Messages sent (with ack)', pt: 'Mensagens enviadas (com confirmação)', es: 'Mensajes enviados (con confirmación)'),
    'confirmadas' => tx(en: 'Confirmed by recipient', pt: 'Confirmadas por quem recebeu', es: 'Confirmadas por el destinatario'),
    'sem_confirmacao' => tx(en: 'Not confirmed in time', pt: 'Sem confirmação no prazo', es: 'Sin confirmación a tiempo'),
    'desistencias' => tx(en: 'Connections given up on', pt: 'Conexões em que o app desistiu', es: 'Conexiones abandonadas'),
    'perdidas_ao_receber' => tx(en: 'Lost on receive', pt: 'Perdidas ao receber', es: 'Perdidos al recibir'),
    _ => tx(en: 'Built-in checks that failed', pt: 'Verificações embutidas que falharam', es: 'Verificaciones internas fallidas'),
  };

  @override
  Widget build(BuildContext context) {
    final summary = AppHealthService.instance.summary();
    final report = AppHealthService.instance.buildReport();
    final healthy =
        summary['sem_confirmacao'] == 0 && summary['desistencias'] == 0 && summary['perdidas_ao_receber'] == 0 && summary['verificacoes_que_falharam'] == 0;

    return AlertDialog(
      key: const ValueKey('dialogo_saude'),
      backgroundColor: AppColors.dialogBackground,
      title: Text(
        tx(en: 'App health', pt: 'Saúde do app', es: 'Salud de la app'),
        style: const TextStyle(color: Colors.white, fontSize: 16),
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(healthy ? Icons.check_circle : Icons.warning_amber_rounded, color: healthy ? AppColors.neonGreen : Colors.orangeAccent, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      healthy
                          ? tx(
                              en: 'No problems detected since the app opened.',
                              pt: 'Nenhum problema detectado desde que o app abriu.',
                              es: 'Ningún problema detectado desde que se abrió la app.',
                            )
                          : tx(
                              en: 'The app detected problems. The report below helps find the cause.',
                              pt: 'O app detectou problemas. O relatório abaixo ajuda a achar a causa.',
                              es: 'La app detectó problemas. El informe ayuda a encontrar la causa.',
                            ),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final entry in summary.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(_label(entry.key), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                      ),
                      Text(
                        '${entry.value}',
                        key: ValueKey('saude_${entry.key}'),
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                tx(
                  en: 'The report has no messages, names, accounts, keys or addresses. It only goes to someone if you copy and send it.',
                  pt: 'O relatório não tem mensagens, nomes, contas, chaves nem endereços. Só vai a alguém se você copiar e enviar.',
                  es: 'El informe no tiene mensajes, nombres, cuentas, claves ni direcciones. Solo llega a alguien si lo copias y lo envías.',
                ),
                style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tx(en: 'Close', pt: 'Fechar', es: 'Cerrar')),
        ),
        TextButton.icon(
          key: const ValueKey('saude_copiar'),
          icon: const Icon(Icons.copy, size: 16),
          label: Text(tx(en: 'Copy report', pt: 'Copiar relatório', es: 'Copiar informe')),
          onPressed: () async {
            try {
              await Clipboard.setData(ClipboardData(text: report));
            } catch (_) {}
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(tx(en: 'Report copied.', pt: 'Relatório copiado.', es: 'Informe copiado.')),
              ),
            );
          },
        ),
      ],
    );
  }
}
