import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_ui.dart';
import '../providers/auth_providers.dart';
import '../widgets/code_prompt.dart';
import '../widgets/auth_shell.dart';
import 'recovery_code_screen.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _email = TextEditingController();
  bool _obscure = true;
  bool _useEmail = false;

  @override
  void initState() {
    super.initState();
    ref.read(authControllerProvider.notifier).clearError();
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final controller = ref.read(authControllerProvider.notifier);
    final email = _useEmail ? _email.text.trim() : '';
    String? otp;
    if (email.isNotEmpty) {
      if (!await controller.requestOtp(email, action: 'register')) return;
      if (!mounted) return;
      otp = await promptCode(
        context,
        title: tx(en: 'Verify your email', pt: 'Verifique seu e-mail', es: 'Verifica tu correo'),
        message: tx(en: 'Enter the code sent to $email', pt: 'Digite o código enviado para $email', es: 'Escribe el código enviado a $email'),
        fromEmail: true,
        maxLength: 6,
        fieldKey: const ValueKey('otp_code'),
      );
      if (otp == null) return;
    }
    final result = await controller.register(_username.text.trim(), _password.text, email: email.isEmpty ? null : email, otp: otp);
    if (!mounted) return;
    if (result == null) return;
    await showRecoveryCodeDialog(
      context,
      loginId: result.session.loginId,
      recoveryCode: result.recoveryCode,
      email: email.isEmpty ? null : email,
      handle: result.session.handle,
      onConfirm: () => controller.completeSignIn(result.session),
    );
  }

  Widget _field(TextEditingController controller, String label, IconData icon, {bool pass = false, Key? key}) {
    return TextFormField(
      key: key ?? ValueKey<String>(label),
      controller: controller,
      obscureText: pass && _obscure,
      style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontFamily: 'system-ui'),
      enableSuggestions: false,
      autocorrect: false,
      spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
      autofillHints: const [],
      decoration: AppUi.field(
        label: label,
        icon: icon,
        suffix: pass
            ? AppUi.passwordToggle(
                _obscure,
                () => setState(() => _obscure = !_obscure),
                tx(en: 'Show or hide password', pt: 'Mostrar ou ocultar a senha', es: 'Mostrar u ocultar la contraseña'),
              )
            : null,
      ),
      validator: (v) => (v ?? '').trim().isEmpty ? tx(en: 'Required field', pt: 'Campo obrigatório', es: 'Campo obligatorio') : null,
    );
  }

  Widget _modeBtn(String label, IconData icon, bool active, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: active ? AppColors.neonCyan : Colors.transparent, borderRadius: BorderRadius.circular(10)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: active ? Colors.black : AppColors.ink(0.38), size: 16),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(color: active ? Colors.black : AppColors.ink(0.38), fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);

    return AuthShell(
      title: tx(en: 'NEW IDENTITY', pt: 'NOVA IDENTIDADE', es: 'NUEVA IDENTIDAD'),
      footer: TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text.rich(
          TextSpan(
            style: TextStyle(color: AppColors.textMuted, fontSize: 14),
            children: [
              TextSpan(
                text: '${tx(en: 'Already have an identity?', pt: 'Já possui identidade?', es: '¿Ya tienes identidad?')} ',
              ),
              TextSpan(
                text: tx(en: 'Log in.', pt: 'Fazer login.', es: 'Iniciar sesión.'),
                style: TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          textAlign: TextAlign.center,
        ),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  _modeBtn(tx(en: 'Anonymous', pt: 'Anônimo', es: 'Anónimo'), Icons.security, !_useEmail, () => setState(() => _useEmail = false)),
                  _modeBtn(tx(en: 'With E-mail', pt: 'Com E-mail', es: 'Con E-mail'), Icons.email, _useEmail, () => setState(() => _useEmail = true)),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _field(
              _username,
              tx(en: 'Display Name', pt: 'Nome de Identificação', es: 'Nombre de Identificación'),
              Icons.login,
              key: const ValueKey('auth_handle'),
            ),
            if (_useEmail) ...[
              const SizedBox(height: 16),
              _field(
                _email,
                tx(en: 'Your Main E-mail', pt: 'Seu E-mail Principal', es: 'Su E-mail Principal'),
                Icons.alternate_email,
                key: const ValueKey('auth_email'),
              ),
            ],
            const SizedBox(height: 16),
            _field(
              _password,
              tx(en: 'Your Password', pt: 'Sua Senha', es: 'Tu Contraseña'),
              Icons.lock_outline,
              pass: true,
              key: const ValueKey('auth_password'),
            ),
            if (authState.error != null) ...[
              const SizedBox(height: 16),
              Text(
                txError(authState.error!),
                style: const TextStyle(color: AppColors.neonRed),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 28),
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: [BoxShadow(color: AppColors.neonCyan.withValues(alpha: 0.2), blurRadius: 15, spreadRadius: -5)],
              ),
              child: AppUi.primaryButton(
                text: tx(en: 'GENERATE KEYS', pt: 'GERAR CHAVES', es: 'GENERAR LLAVES'),
                onPressed: _submit,
                loading: authState.busy,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
