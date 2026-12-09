import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_client.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/services/auth_service.dart';
import '../services/account_service.dart';

class ChangePasswordDialog extends ConsumerStatefulWidget {
  const ChangePasswordDialog({super.key});

  @override
  ConsumerState<ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<ChangePasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await ref.read(authControllerProvider.notifier).changePassword(_current.text, _next.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _error = txError(ref.read(authControllerProvider).error ?? 'ERR_UNKNOWN');
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tx(en: 'Change password', pt: 'Alterar senha', es: 'Cambiar contraseña')),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const ValueKey('password_current'),
                controller: _current,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: tx(en: 'Current password', pt: 'Senha atual', es: 'Contraseña actual'),
                ),
                validator: (value) => (value ?? '').isEmpty ? txError('ERR_MISSING_FIELDS') : null,
              ),
              TextFormField(
                key: const ValueKey('password_new'),
                controller: _next,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: tx(en: 'New password', pt: 'Nova senha', es: 'Nueva contraseña'),
                ),
                validator: (value) =>
                    (value ?? '').length < 8 ? tx(en: 'At least 8 characters', pt: 'Pelo menos 8 caracteres', es: 'Al menos 8 caracteres') : null,
              ),
              TextFormField(
                key: const ValueKey('password_confirm'),
                controller: _confirm,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: tx(en: 'Confirm new password', pt: 'Confirme a nova senha', es: 'Confirma la nueva contraseña'),
                ),
                validator: (value) =>
                    value != _next.text ? tx(en: 'Passwords do not match', pt: 'As senhas não coincidem', es: 'Las contraseñas no coinciden') : null,
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!, style: const TextStyle(color: AppColors.neonRed)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        FilledButton(
          key: const ValueKey('password_submit'),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tx(en: 'Save', pt: 'Salvar', es: 'Guardar')),
        ),
      ],
    );
  }
}

class UniqueNameDialog extends ConsumerStatefulWidget {
  const UniqueNameDialog({super.key, required this.status});

  final UniqueNameStatus status;

  @override
  ConsumerState<UniqueNameDialog> createState() => _UniqueNameDialogState();
}

class _UniqueNameDialogState extends ConsumerState<UniqueNameDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.status.name);
  String? _message;
  bool _available = false;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    try {
      final error = await ref.read(authServiceProvider).checkUniqueName(name);
      if (!mounted) return;
      setState(() {
        _available = error == null;
        _message = error == null ? tx(en: 'Available', pt: 'Disponível', es: 'Disponible') : txError(error);
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _message = txError(error.errorCode));
    }
  }

  Future<void> _save(String name) async {
    setState(() => _busy = true);
    try {
      final saved = await ref.read(authServiceProvider).setUniqueName(name);
      final session = ref.read(authControllerProvider).session;
      if (session != null) ref.read(authControllerProvider.notifier).updateSession(session.copyWith(uniqueName: saved));
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = txError(error.errorCode);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cooldown = widget.status.canChange ? null : widget.status.changeAvailableAt;
    return AlertDialog(
      title: Text(tx(en: 'Unique name', pt: 'Nome único', es: 'Nombre único')),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tx(
                en: '3 to 20 characters: letters, numbers, dots and underscores. Friends can add you with it.',
                pt: '3 a 20 caracteres: letras, números, pontos e sublinhados. Amigos podem te adicionar com ele.',
                es: 'De 3 a 20 caracteres: letras, números, puntos y guiones bajos. Tus amigos pueden añadirte con él.',
              ),
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            if (cooldown != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  tx(
                    en: 'You can change it again after ${MaterialLocalizations.of(context).formatMediumDate(cooldown)}.',
                    pt: 'Você poderá trocar novamente depois de ${MaterialLocalizations.of(context).formatMediumDate(cooldown)}.',
                    es: 'Podrás cambiarlo de nuevo después del ${MaterialLocalizations.of(context).formatMediumDate(cooldown)}.',
                  ),
                  style: const TextStyle(color: Colors.orangeAccent, fontSize: 13),
                ),
              ),
            TextField(
              key: const ValueKey('unique_name_field'),
              controller: _name,
              enabled: cooldown == null,
              maxLength: 20,
              decoration: const InputDecoration(prefixText: '@'),
              onChanged: (_) => setState(() {
                _available = false;
                _message = null;
              }),
              onSubmitted: (_) => _check(),
            ),
            if (_message != null)
              Text(
                _message!,
                key: const ValueKey('unique_name_message'),
                style: TextStyle(color: _available ? AppColors.neonGreen : AppColors.neonRed),
              ),
          ],
        ),
      ),
      actions: [
        if (widget.status.name.isNotEmpty && cooldown == null)
          TextButton(
            key: const ValueKey('unique_name_release'),
            onPressed: _busy ? null : () => _save(''),
            child: Text(tx(en: 'Release', pt: 'Liberar', es: 'Liberar')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        FilledButton(
          key: const ValueKey('unique_name_save'),
          onPressed: _busy || cooldown != null ? null : (_available ? () => _save(_name.text.trim()) : _check),
          child: Text(_available ? tx(en: 'Save', pt: 'Salvar', es: 'Guardar') : tx(en: 'Check', pt: 'Verificar', es: 'Verificar')),
        ),
      ],
    );
  }
}

class TwoFactorDialog extends ConsumerStatefulWidget {
  const TwoFactorDialog({super.key, required this.enabled});

  final bool enabled;

  @override
  ConsumerState<TwoFactorDialog> createState() => _TwoFactorDialogState();
}

class _TwoFactorDialogState extends ConsumerState<TwoFactorDialog> {
  final _code = TextEditingController();
  final _password = TextEditingController();
  TwoFactorSetup? _setup;
  List<String>? _recoveryCodes;
  String? _error;
  bool _busy = false;

  AccountService get _account => AccountService(ref.read(apiClientProvider));

  @override
  void initState() {
    super.initState();
    if (!widget.enabled) _start();
  }

  @override
  void dispose() {
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = txError(error.errorCode));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() => _guard(() async {
    final setup = await _account.setupTwoFactor();
    if (mounted) setState(() => _setup = setup);
  });

  Future<void> _enable() => _guard(() async {
    final codes = await _account.enableTwoFactor(_code.text.trim());
    if (mounted) setState(() => _recoveryCodes = codes);
  });

  Future<void> _disable() => _guard(() async {
    final session = ref.read(authControllerProvider).session!;
    final key = await ref.read(authServiceProvider).authKey(session.loginId, _password.text);
    await _account.disableTwoFactor(key, _code.text.trim());
    if (mounted) Navigator.pop(context, true);
  });

  @override
  Widget build(BuildContext context) {
    final codes = _recoveryCodes;
    final setup = _setup;
    final List<Widget> body;
    if (codes != null) {
      body = [
        Text(
          tx(
            en: 'Save these recovery codes. Each one works once.',
            pt: 'Guarde estes códigos de recuperação. Cada um funciona uma vez.',
            es: 'Guarda estos códigos de recuperación. Cada uno funciona una vez.',
          ),
          style: const TextStyle(color: Colors.orangeAccent),
        ),
        const SizedBox(height: 12),
        SelectableText(
          codes.join('\n'),
          key: const ValueKey('two_factor_recovery_codes'),
          style: const TextStyle(fontFamily: 'monospace', color: AppColors.neonCyan),
        ),
      ];
    } else if (widget.enabled) {
      body = [
        TextField(
          controller: _password,
          obscureText: true,
          decoration: InputDecoration(
            labelText: tx(en: 'Password', pt: 'Senha', es: 'Contraseña'),
          ),
        ),
        TextField(
          controller: _code,
          decoration: InputDecoration(
            labelText: tx(en: 'Code or recovery code', pt: 'Código ou código de recuperação', es: 'Código o código de recuperación'),
          ),
        ),
      ];
    } else {
      body = [
        Text(
          tx(
            en: 'Add this key to your authenticator app, then enter the 6-digit code.',
            pt: 'Adicione esta chave no seu app autenticador e digite o código de 6 números.',
            es: 'Añade esta clave a tu app autenticadora y escribe el código de 6 números.',
          ),
          style: const TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        if (setup == null)
          const LinearProgressIndicator()
        else
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  setup.secret,
                  key: const ValueKey('two_factor_secret'),
                  style: const TextStyle(fontFamily: 'monospace', color: AppColors.neonCyan),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.copy),
                onPressed: () => Clipboard.setData(ClipboardData(text: setup.uri)),
              ),
            ],
          ),
        TextField(
          key: const ValueKey('two_factor_code'),
          controller: _code,
          maxLength: 6,
          decoration: const InputDecoration(hintText: '000000', counterText: ''),
        ),
      ];
    }
    return AlertDialog(
      title: Text(tx(en: 'Two-step verification', pt: 'Verificação em duas etapas', es: 'Verificación en dos pasos')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...body,
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: const TextStyle(color: AppColors.neonRed)),
              ),
          ],
        ),
      ),
      actions: [
        if (codes != null)
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tx(en: 'Done', pt: 'Pronto', es: 'Listo')),
          )
        else ...[
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('two_factor_submit'),
            onPressed: _busy ? null : (widget.enabled ? _disable : _enable),
            child: Text(widget.enabled ? tx(en: 'Disable', pt: 'Desativar', es: 'Desactivar') : tx(en: 'Enable', pt: 'Ativar', es: 'Activar')),
          ),
        ],
      ],
    );
  }
}
