import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_ui.dart';
import '../providers/auth_providers.dart';
import '../services/auth_service.dart';
import '../widgets/code_prompt.dart';
import 'recovery_code_screen.dart';

void showRecoveryDialog(BuildContext context) {
  showDialog<void>(context: context, builder: (_) => const _RecoveryDialog());
}

class _RecoveryDialog extends ConsumerStatefulWidget {
  const _RecoveryDialog();

  @override
  ConsumerState<_RecoveryDialog> createState() => _RecoveryDialogState();
}

class _RecoveryDialogState extends ConsumerState<_RecoveryDialog> {
  final _idCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _isEmail = false;
  bool _useOtp = true;
  bool _obscure = true;
  bool _proc = false;
  bool _otpSending = false;
  bool _otpSent = false;

  @override
  void dispose() {
    _idCtrl.dispose();
    _codeCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Widget _input(TextEditingController ctrl, String hint, IconData icon, {bool pass = false, Key? fieldKey}) {
    return TextFormField(
      key: fieldKey,
      controller: ctrl,
      obscureText: pass && _obscure,
      style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontFamily: 'system-ui'),
      enableSuggestions: false,
      autocorrect: false,
      spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
      autofillHints: const [],
      decoration: AppUi.field(
        hint: hint,
        icon: icon,
        suffix: pass
            ? AppUi.passwordToggle(
                _obscure,
                () => setState(() => _obscure = !_obscure),
                tx(en: 'Show or hide password', pt: 'Mostrar ou ocultar a senha', es: 'Mostrar u ocultar la contraseña'),
              )
            : null,
      ),
    );
  }

  Widget _tab(String label, bool active, VoidCallback onTap, {Key? key}) {
    return Expanded(
      key: key,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: active ? AppColors.neonCyan : Colors.transparent, width: 2)),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(color: active ? AppColors.neonCyan : AppColors.ink(0.24), fontWeight: FontWeight.bold, fontSize: 13),
          ),
        ),
      ),
    );
  }

  Widget _subOpt(String label, IconData icon, bool active, VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: active ? AppColors.neonCyan.withValues(alpha: 0.1) : Colors.black26,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: active ? AppColors.neonCyan : AppColors.ink(0.12)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14, color: active ? AppColors.neonCyan : AppColors.ink(0.3)),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(color: active ? AppColors.neonCyan : AppColors.ink(0.3), fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _requestOtp() async {
    final email = _idCtrl.text.trim();
    if (email.isEmpty) return;
    setState(() => _otpSending = true);
    final sent = await ref.read(authControllerProvider.notifier).requestOtp(email, action: 'recovery');
    if (!mounted) return;
    setState(() {
      _otpSending = false;
      _otpSent = _otpSent || sent;
    });
    _notify(
      sent
          ? tx(
              en: 'If this email has an account, a code was sent.',
              pt: 'Se este e-mail tiver uma conta, um código foi enviado.',
              es: 'Si este correo tiene una cuenta, se envió un código.',
            )
          : txError(ref.read(authControllerProvider).error ?? 'ERR_UNKNOWN'),
    );
  }

  Future<void> _submit() async {
    final identifier = _idCtrl.text.trim();
    final code = _codeCtrl.text.trim();
    final password = _passCtrl.text;
    if (identifier.isEmpty || code.isEmpty) {
      _notify(txError('ERR_MISSING_FIELDS'));
      return;
    }
    if (password.length < 8) {
      _notify(
        tx(
          en: 'The new password needs at least 8 characters',
          pt: 'A nova senha precisa de pelo menos 8 caracteres',
          es: 'La nueva contraseña necesita al menos 8 caracteres',
        ),
      );
      return;
    }
    setState(() => _proc = true);
    final controller = ref.read(authControllerProvider.notifier);
    final emailReset = _isEmail && _useOtp;
    final result = await withSecondFactor<ResetResult>(
      context,
      ref,
      (secondFactor) => emailReset
          ? controller.resetWithEmail(identifier, password, code, totp: secondFactor)
          : controller.resetWithRecoveryCode(identifier, password, code, totp: secondFactor),
    );
    if (!mounted) return;
    setState(() => _proc = false);
    if (result == null) {
      _notify(txError(ref.read(authControllerProvider).error ?? 'ERR_UNKNOWN'));
      return;
    }
    final newCode = result.newRecoveryCode;
    if (newCode != null) {
      await showRecoveryCodeDialog(
        context,
        loginId: result.session.loginId,
        recoveryCode: newCode,
        email: result.session.email,
        handle: result.session.handle,
        onConfirm: () {},
      );
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    controller.completeSignIn(result.session);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: AppColors.textPrimary.withValues(alpha: 0.05)),
      ),
      title: Text(
        tx(en: 'Recover Identity', pt: 'Recuperar Identidade', es: 'Recuperar Identidad'),
        style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w900),
      ),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    _tab(
                      tx(en: 'Anonymous Account', pt: 'Conta Anônima', es: 'Cuenta Anónima'),
                      !_isEmail,
                      () => setState(() {
                        _isEmail = false;
                        _codeCtrl.clear();
                      }),
                    ),
                    _tab(
                      tx(en: 'Email Account', pt: 'Conta de E-mail', es: 'Cuenta de E-mail'),
                      _isEmail,
                      () => setState(() {
                        _isEmail = true;
                        _codeCtrl.clear();
                      }),
                      key: const ValueKey('recovery_tab_email'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _input(
                _idCtrl,
                _isEmail ? 'example@email.com' : 'A8XF-9M2Q...',
                _isEmail ? Icons.alternate_email : Icons.badge,
                fieldKey: const ValueKey('recovery_identifier'),
              ),
              if (_isEmail) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    _subOpt(tx(en: 'Via E-mail', pt: 'Via E-mail', es: 'Vía E-mail'), Icons.mail_outline, _useOtp, () => setState(() => _useOtp = true)),
                    const SizedBox(width: 8),
                    _subOpt(
                      tx(en: 'Via Code', pt: 'Via Código', es: 'Vía Código'),
                      Icons.description_outlined,
                      !_useOtp,
                      () => setState(() => _useOtp = false),
                    ),
                  ],
                ),
                if (_useOtp) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const ValueKey('recovery_request_otp'),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.3)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: _otpSending ? null : _requestOtp,
                      icon: _otpSending
                          ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neonCyan))
                          : Icon(Icons.send_to_mobile, size: 16, color: AppColors.neonCyan),
                      label: Text(
                        tx(en: 'REQUEST CODE VIA EMAIL', pt: 'SOLICITAR CÓDIGO NO E-MAIL', es: 'SOLICITAR CÓDIGO POR E-MAIL'),
                        style: TextStyle(color: AppColors.neonCyan, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  if (_otpSent) ...[const SizedBox(height: 8), const EmailSpamHint()],
                ],
              ],
              const SizedBox(height: 12),
              _input(_codeCtrl, (_isEmail && _useOtp) ? '000000' : 'A8XF-9M2Q...', Icons.vpn_key_outlined, fieldKey: const ValueKey('recovery_code')),
              const SizedBox(height: 12),
              _input(_passCtrl, '••••••••', Icons.lock_reset_rounded, pass: true, fieldKey: const ValueKey('recovery_new_password')),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            tx(en: 'CANCEL', pt: 'CANCELAR', es: 'CANCELAR'),
            style: TextStyle(color: AppColors.ink(0.38)),
          ),
        ),
        ElevatedButton(
          key: const ValueKey('recovery_submit'),
          onPressed: _proc ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.neonCyan,
            foregroundColor: AppColors.background,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: _proc
              ? SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.background))
              : Text(
                  tx(en: 'RESET', pt: 'REDEFINIR', es: 'REINICIAR'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
        ),
      ],
    );
  }
}
