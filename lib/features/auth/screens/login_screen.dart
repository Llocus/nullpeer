import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_ui.dart';
import '../../../widgets/app_logo.dart';
import '../providers/auth_providers.dart';
import '../widgets/code_prompt.dart';
import '../widgets/accessibility_button.dart';
import 'recovery_screen.dart';
import 'register_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    ref.read(authControllerProvider.notifier).clearError();
  }

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _push(Widget screen) =>
      Navigator.of(context)
          .push(PageRouteBuilder(transitionDuration: Duration.zero, reverseTransitionDuration: Duration.zero, pageBuilder: (_, _, _) => screen));

  void _toggleRegister() {
    _identifierController.clear();
    _passwordController.clear();
    _push(const RegisterScreen());
  }

  void _forgotKey() {
    showRecoveryDialog(context);
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _loading = true);
    final controller = ref.read(authControllerProvider.notifier);
    final identifier = _identifierController.text.trim();
    final password = _passwordController.text;
    final ok = await withSecondFactor<bool>(context, ref, (code) async => await controller.login(identifier, password, totp: code) ? true : null);
    if (!mounted) return;
    setState(() => _loading = false);
    final error = ref.read(authControllerProvider).error;
    if (ok == null && error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(txError(error)), behavior: SnackBarBehavior.floating, backgroundColor: Colors.redAccent));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      floatingActionButtonLocation: FloatingActionButtonLocation.endTop,
      floatingActionButton: const SafeArea(child: AccessibilityButton()),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.background, AppColors.surface, AppColors.background],
          ),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.neonCyan.withValues(alpha: 0.05),
                        border: Border.all(color: AppColors.neonCyan.withValues(alpha: 0.2)),
                      ),
                      child: const AppLogo(size: 68),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'NULLPEER',
                      style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: AppColors.textPrimary, letterSpacing: 4),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tx(en: 'Access your account', pt: 'Acesso à sua conta', es: 'Acceso a tu cuenta'),
                      style: TextStyle(color: AppColors.textMuted, fontSize: 15),
                    ),
                    const SizedBox(height: 32),
                    Container(
                      padding: const EdgeInsets.all(32),
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppColors.textPrimary.withValues(alpha: 0.08)),
                      ),
                      child: Column(
                        children: [
                          TextFormField(
                            key: const ValueKey('login_identifier'),
                            controller: _identifierController,
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontFamily: 'system-ui'),
                            enableSuggestions: false,
                            autocorrect: false,
                            spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
                            autofillHints: const [],
                            decoration: AppUi.field(
                              label: tx(en: 'Secret ID or E-mail', pt: 'ID Secreto ou E-mail', es: 'ID Secreto o Correo'),
                              hint: tx(en: 'Ex: A8XF-9M2Q or email@.com', pt: 'Ex: A8XF-9M2Q ou email@.com', es: 'Ej: A8XF-9M2Q o email@.com'),
                              icon: Icons.login,
                            ),
                            validator: (v) => (v ?? '').trim().isEmpty ? tx(en: 'Required field', pt: 'Campo obrigatório', es: 'Campo obligatorio') : null,
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const ValueKey('login_password'),
                            controller: _passwordController,
                            obscureText: _obscure,
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontFamily: 'system-ui'),
                            enableSuggestions: false,
                            autocorrect: false,
                            spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
                            autofillHints: const [],
                            decoration: AppUi.field(
                              label: tx(en: 'Password', pt: 'Senha', es: 'Contraseña'),
                              hint: '••••••••',
                              icon: Icons.lock_outline,
                              suffix: AppUi.passwordToggle(
                                _obscure,
                                () => setState(() => _obscure = !_obscure),
                                tx(en: 'Show or hide password', pt: 'Mostrar ou ocultar a senha', es: 'Mostrar u ocultar la contraseña'),
                              ),
                            ),
                            validator: (v) => (v ?? '').isEmpty ? tx(en: 'Required field', pt: 'Campo obrigatório', es: 'Campo obligatorio') : null,
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.textMuted,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                  minimumSize: const Size(0, 32),
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                key: const ValueKey('login_forgot'),
                                onPressed: _forgotKey,
                                child: Text(
                                  tx(en: 'Forgot password', pt: 'Esqueci a senha', es: 'Olvidé mi contraseña'),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 28),
                          Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [BoxShadow(color: AppColors.neonCyan.withValues(alpha: 0.2), blurRadius: 15, spreadRadius: -5)],
                            ),
                            key: const ValueKey('login_submit'),
                            child: AppUi.primaryButton(
                              text: tx(en: 'LOG IN', pt: 'INICIAR SESSÃO', es: 'INICIAR SESIÓN'),
                              loading: _loading,
                              onPressed: _loading ? null : _submit,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    TextButton(
                      key: const ValueKey('login_register'),
                      onPressed: _toggleRegister,
                      child: Text.rich(
                        TextSpan(
                          style: TextStyle(color: AppColors.textMuted, fontSize: 14),
                          children: [
                            TextSpan(
                              text: '${tx(en: "Don't have an account?", pt: 'Não possui uma conta?', es: '¿No tienes una cuenta?')} ',
                            ),
                            TextSpan(
                              text: tx(en: 'Create account.', pt: 'Criar conta.', es: 'Crear cuenta.'),
                              style: TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
