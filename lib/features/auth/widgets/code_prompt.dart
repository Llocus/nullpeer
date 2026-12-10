import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../providers/auth_providers.dart';

String emailSpamHint() => tx(
  en: "Didn't get it? Check your spam or junk folder.",
  pt: 'Não chegou? Confira a caixa de spam ou lixo eletrônico.',
  es: '¿No llegó? Revisa la carpeta de spam o correo no deseado.',
);

class EmailSpamHint extends StatelessWidget {
  const EmailSpamHint({super.key, this.textAlign = TextAlign.start});

  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) => Text(
    emailSpamHint(),
    key: const ValueKey('email_spam_hint'),
    textAlign: textAlign,
    style: const TextStyle(color: AppColors.statusAway, fontSize: 12),
  );
}

Future<String?> promptCode(
  BuildContext context, {
  required String title,
  required String message,
  String? error,
  bool fromEmail = false,
  int maxLength = 32,
  Key? fieldKey,
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.5)),
      ),
      title: Text(
        title,
        style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.ink(0.7)),
          ),
          if (fromEmail) ...[const SizedBox(height: 8), const EmailSpamHint(textAlign: TextAlign.center)],
          if (error != null) ...[const SizedBox(height: 8), Text(error, style: const TextStyle(color: AppColors.neonRed, fontSize: 13))],
          const SizedBox(height: 20),
          TextField(
            key: fieldKey,
            controller: controller,
            autofocus: true,
            maxLength: maxLength,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.neonCyan, fontSize: 24, letterSpacing: 6, fontWeight: FontWeight.bold),
            decoration: InputDecoration(
              counterText: '',
              filled: true,
              fillColor: const Color(0xFF0B101E),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              hintText: '000000',
            ),
            onSubmitted: (value) => Navigator.of(dialogContext).pop(value.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(
            tx(en: 'CANCEL', pt: 'CANCELAR', es: 'CANCELAR'),
            style: TextStyle(color: AppColors.ink(0.54)),
          ),
        ),
        ElevatedButton(
          key: const ValueKey('code_prompt_confirm'),
          onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: AppColors.background),
          child: Text(
            tx(en: 'CONFIRM', pt: 'CONFIRMAR', es: 'CONFIRMAR'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
  ).then((value) => value == null || value.isEmpty ? null : value);
}

Future<T?> withSecondFactor<T>(BuildContext context, WidgetRef ref, Future<T?> Function(String? code) action) async {
  String? code;
  while (true) {
    final result = await action(code);
    if (result != null) return result;
    final error = ref.read(authControllerProvider).error;
    if (error != 'ERR_2FA_REQUIRED' && error != 'ERR_2FA_INVALID') return null;
    if (!context.mounted) return null;
    code = await promptCode(
      context,
      title: tx(en: 'Two-step verification', pt: 'Verificação em duas etapas', es: 'Verificación en dos pasos'),
      message: tx(
        en: 'Enter the 6-digit code from your authenticator app, or a recovery code.',
        pt: 'Digite o código de 6 números do seu app autenticador, ou um código de recuperação.',
        es: 'Escribe el código de 6 números de tu app autenticadora, o un código de recuperación.',
      ),
      error: error == 'ERR_2FA_INVALID' ? txError(error!) : null,
      fieldKey: const ValueKey('second_factor_code'),
    );
    if (code == null) return null;
  }
}
