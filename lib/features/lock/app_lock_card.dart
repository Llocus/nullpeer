import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/translations.dart';
import '../../core/lock/app_lock.dart';
import '../../core/preferences/app_preferences.dart';
import '../../core/preferences/preferences_provider.dart';
import '../../core/theme.dart';
import '../auth/providers/auth_providers.dart';
import 'lock_screen.dart';

class AppLockCard extends ConsumerStatefulWidget {
  const AppLockCard({super.key});

  @override
  ConsumerState<AppLockCard> createState() => _AppLockCardState();
}

class _AppLockCardState extends ConsumerState<AppLockCard> {
  late final AppLock _lock = ref.read(appLockProvider);
  bool _biometricsSupported = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _lock.biometricsSupported().then((value) {
      if (mounted) setState(() => _biometricsSupported = value);
    });
  }

  String _delayLabel(int seconds) => switch (seconds) {
    0 => tx(en: 'Right away', pt: 'Assim que sair', es: 'Al salir'),
    60 => tx(en: '1 minute', pt: '1 minuto', es: '1 minuto'),
    300 => tx(en: '5 minutes', pt: '5 minutos', es: '5 minutos'),
    900 => tx(en: '15 minutes', pt: '15 minutos', es: '15 minutos'),
    _ => tx(en: '1 hour', pt: '1 hora', es: '1 hora'),
  };

  void _say(String? message) => setState(() => _notice = message);

  void _sayResult(PinResult result) => _say(
    result == PinResult.wait
        ? tx(
            en: 'Too many tries. Wait a moment and try again.',
            pt: 'Muitas tentativas. Espere um pouco e tente de novo.',
            es: 'Demasiados intentos. Espera un momento e inténtalo de nuevo.',
          )
        : tx(en: 'Wrong PIN.', pt: 'PIN incorreto.', es: 'PIN incorrecto.'),
  );

  Future<void> _enable() async {
    final pin = await askNewPin(context);
    if (pin == null || !mounted) return;
    if (!await _lock.setPin(pin)) {
      _say(
        tx(
          en: 'This device has no secure vault to store the lock.',
          pt: 'Este aparelho não tem um cofre seguro para guardar o bloqueio.',
          es: 'Este dispositivo no tiene una bóveda segura para guardar el bloqueo.',
        ),
      );
      return;
    }
    final userId = ref.read(authControllerProvider).session?.userId;
    final preferences = ref.read(appPreferencesProvider);
    final hid = userId != null && preferences.notificationDetail(userId) == NotificationDetail.full;
    if (hid) await preferences.setNotificationDetail(userId, NotificationDetail.hidden);
    if (!mounted) return;
    _say(
      hid
          ? tx(
              en: 'Lock on. We hid notifications (no name or text); you can change this in Notifications.',
              pt: 'Bloqueio ligado. Deixamos as notificações ocultas (sem nome nem texto); você pode mudar isso em Notificações.',
              es: 'Bloqueo activado. Ocultamos las notificaciones (sin nombre ni texto); puedes cambiarlo en Notificaciones.',
            )
          : null,
    );
  }

  Future<void> _change() async {
    final current = await askCurrentPin(context, tx(en: 'Enter the current PIN', pt: 'Digite o PIN atual', es: 'Escribe el PIN actual'));
    if (current == null || !mounted) return;
    final confirmed = await _lock.confirm(current);
    if (!mounted) return;
    if (confirmed != PinResult.ok) return _sayResult(confirmed);
    final next = await askNewPin(context);
    if (next == null || !mounted) return;
    final saved = await _lock.setPin(next);
    if (!mounted) return;
    _say(saved ? tx(en: 'PIN changed.', pt: 'PIN trocado.', es: 'PIN cambiado.') : tx(en: 'Invalid PIN.', pt: 'PIN inválido.', es: 'PIN inválido.'));
  }

  Future<void> _disable() async {
    final current = await askCurrentPin(
      context,
      tx(en: 'Enter the PIN to turn the lock off', pt: 'Digite o PIN para desligar o bloqueio', es: 'Escribe el PIN para apagar el bloqueo'),
    );
    if (current == null || !mounted) return;
    final result = await _lock.disable(current);
    if (!mounted) return;
    if (result == PinResult.ok) {
      _say(tx(en: 'Lock turned off.', pt: 'Bloqueio desligado.', es: 'Bloqueo apagado.'));
    } else {
      _sayResult(result);
    }
  }

  Future<void> _setBiometrics(bool value) async {
    if (!value) return _lock.setBiometrics(false);
    final result = await _lock.verifyBiometrics(
      title: tx(en: 'Turn on biometrics', pt: 'Ligar a biometria', es: 'Activar la biometría'),
      subtitle: tx(en: 'Confirm it is you', pt: 'Confirme que é você', es: 'Confirma que eres tú'),
      cancel: tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
    );
    if (result == BiometricResult.ok) {
      await _lock.setBiometrics(true);
    } else if (result == BiometricResult.unavailable && mounted) {
      _say(
        tx(
          en: 'Register a fingerprint or face in the device settings first.',
          pt: 'Cadastre uma impressão digital ou rosto nas configurações do aparelho primeiro.',
          es: 'Registra primero una huella o rostro en los ajustes del dispositivo.',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _lock,
    builder: (context, _) {
      final enabled = _lock.enabled;
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border.withValues(alpha: 0.8), width: 0.8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(enabled ? Icons.lock_rounded : Icons.lock_open_rounded, color: enabled ? AppColors.neonCyan : AppColors.textMuted, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    enabled
                        ? tx(en: 'App lock on', pt: 'Bloqueio do app ligado', es: 'Bloqueo de la app activado')
                        : tx(en: 'App lock off', pt: 'Bloqueio do app desligado', es: 'Bloqueo de la app apagado'),
                    key: const ValueKey('lock_state'),
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              tx(
                en: 'Asks for a PIN (and biometrics, if you want) to open the app, even with the phone unlocked. Applies to this device. The PIN is not stored: only an encrypted result in the system vault.',
                pt: 'Pede um PIN (e a biometria, se quiser) para abrir o app, mesmo com o celular desbloqueado. Vale para este aparelho. O PIN não é guardado: só um resultado cifrado no cofre do sistema.',
                es: 'Pide un PIN (y la biometría, si quieres) para abrir la app, incluso con el teléfono desbloqueado. Vale para este dispositivo. El PIN no se guarda: solo un resultado cifrado en la bóveda del sistema.',
              ),
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            if (!_lock.available)
              Text(
                tx(
                  en: 'The browser has no secure vault, so the app lock is available only in the installed app.',
                  pt: 'O navegador não tem um cofre seguro, então o bloqueio do app só existe no app instalado.',
                  es: 'El navegador no tiene una bóveda segura, así que el bloqueo solo existe en la app instalada.',
                ),
                key: const ValueKey('lock_unavailable'),
                style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
              )
            else if (!enabled)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('lock_enable'),
                  onPressed: _enable,
                  icon: const Icon(Icons.pin_outlined, size: 18),
                  label: Text(tx(en: 'Turn on PIN lock', pt: 'Ativar bloqueio com PIN', es: 'Activar bloqueo con PIN')),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.neonCyan,
                    side: BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.5)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              )
            else ...[
              SwitchListTile(
                key: const ValueKey('lock_biometrics_switch'),
                contentPadding: EdgeInsets.zero,
                activeThumbColor: AppColors.neonCyan,
                title: Text(
                  tx(en: 'Use biometrics', pt: 'Usar biometria', es: 'Usar biometría'),
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
                subtitle: Text(
                  _biometricsSupported
                      ? tx(
                          en: 'Fingerprint or face. The PIN still works.',
                          pt: 'Impressão digital ou rosto. O PIN continua valendo.',
                          es: 'Huella o rostro. El PIN sigue valiendo.',
                        )
                      : tx(
                          en: 'Not available on this device (needs Android 9 or newer with biometrics enrolled).',
                          pt: 'Não disponível neste aparelho (precisa de Android 9 ou mais novo, com biometria cadastrada).',
                          es: 'No disponible en este dispositivo (requiere Android 9 o más nuevo con biometría registrada).',
                        ),
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                value: _lock.biometrics && _biometricsSupported,
                onChanged: _biometricsSupported ? _setBiometrics : null,
              ),
              const SizedBox(height: 6),
              Text(
                tx(en: 'Lock after leaving the app', pt: 'Bloquear depois de sair do app', es: 'Bloquear tras salir de la app'),
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final seconds in AppLock.delays)
                    ChoiceChip(
                      key: ValueKey('lock_delay_$seconds'),
                      label: Text(_delayLabel(seconds)),
                      selected: _lock.delay == seconds,
                      onSelected: (_) => _lock.setDelay(seconds),
                    ),
                ],
              ),
              if (_lock.delay == 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tx(
                      en: 'With "Right away", returning from the file picker or camera also asks for the PIN.',
                      pt: 'Com "Assim que sair", voltar do seletor de arquivos ou da câmera também pede o PIN.',
                      es: 'Con "Al salir", volver del selector de archivos o de la cámara también pide el PIN.',
                    ),
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                ),
              SwitchListTile(
                key: const ValueKey('lock_hide_recents'),
                contentPadding: EdgeInsets.zero,
                activeThumbColor: AppColors.neonCyan,
                title: Text(
                  tx(
                    en: 'Hide in recent apps and block screenshots',
                    pt: 'Esconder nos apps recentes e bloquear capturas',
                    es: 'Ocultar en apps recientes y bloquear capturas',
                  ),
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
                subtitle: Text(
                  tx(
                    en: 'NullPeer does not show in the recent apps list and screenshots are blocked. Turn off if you need screenshots.',
                    pt: 'A tela do NullPeer não aparece na lista de apps recentes e não dá para tirar print. Desligue se precisar fazer capturas.',
                    es: 'NullPeer no aparece en la lista de apps recientes y no se pueden hacer capturas. Apágalo si necesitas capturas.',
                  ),
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                value: _lock.hideInRecents,
                onChanged: _lock.setHideInRecents,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    key: const ValueKey('lock_change'),
                    onPressed: _change,
                    child: Text(tx(en: 'Change PIN', pt: 'Trocar PIN', es: 'Cambiar PIN')),
                  ),
                  OutlinedButton(
                    key: const ValueKey('lock_disable'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.5)),
                    ),
                    onPressed: _disable,
                    child: Text(tx(en: 'Turn off lock', pt: 'Desligar bloqueio', es: 'Apagar bloqueo')),
                  ),
                ],
              ),
            ],
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _notice!,
                  key: const ValueKey('lock_notice'),
                  style: const TextStyle(color: AppColors.neonCyan, fontSize: 12),
                ),
              ),
          ],
        ),
      );
    },
  );
}

Future<String?> askNewPin(BuildContext context) async {
  final first = await _pinDialog(
    context,
    title: tx(en: 'Choose a PIN', pt: 'Escolha um PIN', es: 'Elige un PIN'),
    hint: tx(
      en: '${Pin.minLength} to ${Pin.maxLength} digits',
      pt: 'De ${Pin.minLength} a ${Pin.maxLength} números',
      es: 'De ${Pin.minLength} a ${Pin.maxLength} números',
    ),
    validate: (value) {
      if (!Pin.valid(value)) return _lengthError();
      if (!Pin.weak(value)) return null;
      return tx(
        en: 'That PIN is easy to guess. Pick another.',
        pt: 'Esse PIN é fácil de adivinhar. Escolha outro.',
        es: 'Ese PIN es fácil de adivinar. Elige otro.',
      );
    },
  );
  if (first == null || !context.mounted) return null;
  return _pinDialog(
    context,
    title: tx(en: 'Repeat the PIN', pt: 'Repita o PIN', es: 'Repite el PIN'),
    hint: tx(en: 'Type the same PIN', pt: 'Digite o mesmo PIN', es: 'Escribe el mismo PIN'),
    validate: (value) => value == first ? null : tx(en: 'The PINs do not match.', pt: 'Os PINs não são iguais.', es: 'Los PIN no coinciden.'),
  );
}

Future<String?> askCurrentPin(BuildContext context, String title) => _pinDialog(
  context,
  title: title,
  hint: tx(en: 'Current PIN', pt: 'PIN atual', es: 'PIN actual'),
  validate: (value) => Pin.valid(value) ? null : _lengthError(),
);

String _lengthError() => tx(
  en: 'Use ${Pin.minLength} to ${Pin.maxLength} digits.',
  pt: 'Use de ${Pin.minLength} a ${Pin.maxLength} números.',
  es: 'Usa de ${Pin.minLength} a ${Pin.maxLength} números.',
);

Future<String?> _pinDialog(BuildContext context, {required String title, required String hint, required String? Function(String) validate}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _PinDialog(title: title, hint: hint, validate: validate),
    );

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.title, required this.hint, required this.validate});

  final String title;
  final String hint;
  final String? Function(String) validate;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final error = widget.validate(_controller.text);
    if (error == null) {
      Navigator.pop(context, _controller.text);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: AppColors.surface,
    title: Text(widget.title, style: const TextStyle(color: Colors.white, fontSize: 16)),
    content: TextField(
      key: const ValueKey('lock_pin_field'),
      controller: _controller,
      autofocus: true,
      obscureText: true,
      keyboardType: TextInputType.number,
      maxLength: Pin.maxLength,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      style: const TextStyle(color: Colors.white, letterSpacing: 6, fontSize: 20),
      decoration: InputDecoration(
        hintText: widget.hint,
        counterText: '',
        errorText: _error,
        filled: true,
        fillColor: AppColors.background,
        border: const OutlineInputBorder(),
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(
          tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
          style: const TextStyle(color: AppColors.textMuted),
        ),
      ),
      FilledButton(
        key: const ValueKey('lock_pin_confirm'),
        onPressed: _submit,
        child: Text(tx(en: 'Continue', pt: 'Continuar', es: 'Continuar')),
      ),
    ],
  );
}
