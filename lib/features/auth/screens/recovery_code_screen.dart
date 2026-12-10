import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/files/file_export.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';

Future<void> showRecoveryCodeDialog(
  BuildContext context, {
  required String loginId,
  required String recoveryCode,
  String? email,
  String? handle,
  required VoidCallback onConfirm,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RecoveryCodeDialog(loginId: loginId, recoveryCode: recoveryCode, email: email, handle: handle, onConfirm: onConfirm),
  );
}

class _RecoveryCodeDialog extends StatefulWidget {
  const _RecoveryCodeDialog({required this.loginId, required this.recoveryCode, this.email, this.handle, required this.onConfirm});

  final String loginId;
  final String recoveryCode;
  final String? email;
  final String? handle;
  final VoidCallback onConfirm;

  @override
  State<_RecoveryCodeDialog> createState() => _RecoveryCodeDialogState();
}

class _RecoveryCodeDialogState extends State<_RecoveryCodeDialog> {
  String get _clipboardText {
    final primaryId = (widget.email != null && widget.email!.isNotEmpty) ? widget.email! : widget.loginId;
    final handleLine = (widget.handle != null && widget.handle!.isNotEmpty) ? 'Handle: ${widget.handle}\n' : '';
    return 'Login ID: $primaryId\n'
        'Secret ID: ${widget.loginId}\n'
        '$handleLine'
        'Recovery Code: ${widget.recoveryCode}';
  }

  Widget _infoBox(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: AppColors.ink(0.38), fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1),
        ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.black45,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.2)),
          ),
          child: SelectableText(
            value,
            style: TextStyle(color: color, fontWeight: FontWeight.bold, letterSpacing: 1.2),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  Widget _actionButton({required IconData icon, required String label, required Color color, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: const BorderSide(color: Colors.redAccent, width: 1.5),
      ),
      title: Column(
        children: [
          const Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 48),
          const SizedBox(height: 16),
          Text(
            tx(en: 'Save your recovery data', pt: 'Salve seus dados de recuperação', es: 'Guarda tus datos de recuperación'),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w900, fontSize: 20),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 24),
            _infoBox(
              tx(en: 'LOGIN ID', pt: 'ID DE LOGIN', es: 'ID DE LOGIN'),
              (widget.email != null && widget.email!.isNotEmpty) ? widget.email! : widget.loginId,
              AppColors.neonCyan,
            ),
            if (widget.email != null) ...[
              const SizedBox(height: 12),
              _infoBox(tx(en: 'SECRET ID', pt: 'ID SECRETO', es: 'ID SECRETO'), widget.loginId, AppColors.ink(0.38)),
            ],
            if (widget.handle != null && widget.handle!.isNotEmpty) ...[
              const SizedBox(height: 12),
              _infoBox(tx(en: 'HANDLE', pt: 'HANDLE', es: 'HANDLE'), widget.handle!, AppColors.neonCyan),
            ],
            const SizedBox(height: 12),
            _infoBox(tx(en: 'RECOVERY CODE', pt: 'CÓDIGO DE RECUPERAÇÃO', es: 'CÓDIGO DE RECUPERACIÓN'), widget.recoveryCode, Colors.redAccent),
            const SizedBox(height: 32),
            Row(
              children: [
                if (canExportText) ...[
                  Expanded(
                    child: _actionButton(
                      icon: Icons.download_rounded,
                      label: tx(en: 'Download .txt', pt: 'Baixar .txt', es: 'Descargar .txt'),
                      color: AppColors.neonCyan,
                      onTap: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final saved = await exportText('nullpeer_${widget.loginId}.txt', _clipboardText);
                        if (saved != null) {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(tx(en: 'Saved to $saved', pt: 'Salvo em $saved', es: 'Guardado en $saved')),
                            ),
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: _actionButton(
                    icon: Icons.copy_all_rounded,
                    label: tx(en: 'Copy text', pt: 'Copiar texto', es: 'Copiar texto'),
                    color: AppColors.ink(0.7),
                    onTap: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      await Clipboard.setData(ClipboardData(text: _clipboardText));
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(tx(en: 'Copied', pt: 'Copiado', es: 'Copiado')),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      actions: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
              widget.onConfirm();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.neonCyan,
              foregroundColor: AppColors.background,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: Text(
              tx(en: 'CONFIRM', pt: 'CONFIRMAR', es: 'CONFIRMAR').toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}
