import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/translations.dart';
import '../../core/lock/app_lock.dart';
import '../../core/theme.dart';
import '../auth/providers/auth_providers.dart';

final appLockProvider = Provider<AppLock>((ref) => AppLock());

class LockHost extends ConsumerStatefulWidget {
  const LockHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LockHost> createState() => _LockHostState();
}

class _LockHostState extends ConsumerState<LockHost> {
  late final AppLock _lock;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lock = ref.read(appLockProvider);
    _lifecycle = AppLifecycleListener(onHide: _lock.backgrounded, onPause: _lock.backgrounded, onResume: _lock.resumed, onStateChange: (_) => setState(() {}));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _lock,
    builder: (context, child) {
      final locked = _lock.locked;
      final covered = _lock.enabled && _lock.hideInRecents && WidgetsBinding.instance.lifecycleState == AppLifecycleState.inactive;
      return Stack(
        children: [
          ExcludeSemantics(
            excluding: locked,
            child: IgnorePointer(ignoring: locked, child: child),
          ),
          if (locked)
            Positioned.fill(
              child: HeroControllerScope.none(
                child: Navigator(
                  key: const ValueKey('lock_navigator'),
                  onGenerateRoute: (_) => PageRouteBuilder<void>(
                    pageBuilder: (_, _, _) => LockScreen(key: const ValueKey('lock_screen'), lock: _lock),
                  ),
                ),
              ),
            )
          else if (covered)
            const Positioned.fill(child: ColoredBox(color: AppColors.background)),
        ],
      );
    },
    child: widget.child,
  );
}

class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key, required this.lock});

  final AppLock lock;

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  final _focus = FocusNode();
  String _digits = '';
  String? _message;
  bool _checking = false;
  bool _biometrics = false;
  Timer? _clock;

  AppLock get _lock => widget.lock;

  @override
  void initState() {
    super.initState();
    _startClock();
    unawaited(_prepareBiometrics());
  }

  @override
  void dispose() {
    _clock?.cancel();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _prepareBiometrics() async {
    final ready = await _lock.biometricsReady();
    if (!mounted) return;
    setState(() => _biometrics = ready);
    if (ready && _lock.remainingWait == Duration.zero) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (mounted && _lock.locked) await _useBiometrics();
    }
  }

  Future<void> _useBiometrics() async {
    final result = await _lock.unlockWithBiometrics(
      title: tx(en: 'Unlock NullPeer', pt: 'Desbloquear o NullPeer', es: 'Desbloquear NullPeer'),
      subtitle: tx(en: 'Confirm it is you', pt: 'Confirme que é você', es: 'Confirma que eres tú'),
      cancel: tx(en: 'Use PIN', pt: 'Usar o PIN', es: 'Usar el PIN'),
    );
    if (!mounted || result != BiometricResult.failed) return;
    setState(
      () => _message = tx(
        en: 'Not recognized. Try again or use the PIN.',
        pt: 'Não reconhecemos. Tente de novo ou use o PIN.',
        es: 'No se reconoció. Inténtalo de nuevo o usa el PIN.',
      ),
    );
  }

  void _startClock() {
    _clock?.cancel();
    if (_lock.remainingWait == Duration.zero) return;
    _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() {});
      if (_lock.remainingWait == Duration.zero) {
        timer.cancel();
        _message = null;
      }
    });
  }

  Future<void> _type(String digit) async {
    if (_checking || _lock.remainingWait > Duration.zero || _digits.length >= _lock.length) return;
    setState(() {
      _digits += digit;
      _message = null;
    });
    if (_digits.length == _lock.length) await _check();
  }

  void _erase() {
    if (_checking || _digits.isEmpty) return;
    setState(() {
      _digits = _digits.substring(0, _digits.length - 1);
      _message = null;
    });
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final result = await _lock.unlock(_digits);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _digits = '';
      if (result == PinResult.wrong) {
        final left = Pin.freeAttempts - _lock.failures;
        _message = left > 0
            ? tx(
                en: 'Wrong PIN. $left ${left == 1 ? 'try' : 'tries'} left before waiting.',
                pt: 'PIN incorreto. Mais $left ${left == 1 ? 'tentativa' : 'tentativas'} antes de esperar.',
                es: 'PIN incorrecto. Quedan $left ${left == 1 ? 'intento' : 'intentos'} antes de esperar.',
              )
            : tx(en: 'Wrong PIN.', pt: 'PIN incorreto.', es: 'PIN incorrecto.');
        HapticFeedback.heavyImpact();
      }
    });
    if (result == PinResult.wait) _startClock();
  }

  Future<void> _forgot() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(
          tx(en: 'Forgot PIN', pt: 'Esqueci o PIN', es: 'Olvidé el PIN'),
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
        content: Text(
          tx(
            en: 'The PIN cannot be recovered. To use the app again you must sign out of your account on this device and sign in again with your login ID. The lock is removed. Chats stored only on this device may not come back.',
            pt: 'Não dá para recuperar o PIN. Para voltar a usar o app você precisa sair da sua conta neste aparelho e entrar de novo com o seu ID de login. O bloqueio é removido. Conversas guardadas só neste aparelho podem não voltar.',
            es: 'El PIN no se puede recuperar. Para volver a usar la app debes cerrar sesión en este dispositivo y entrar de nuevo con tu ID de acceso. El bloqueo se elimina. Las conversaciones guardadas solo en este dispositivo pueden no volver.',
          ),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
              style: const TextStyle(color: AppColors.textMuted),
            ),
          ),
          FilledButton(
            key: const ValueKey('lock_forgot_confirm'),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tx(en: 'Sign out', pt: 'Sair da conta', es: 'Cerrar sesión')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _lock.reset();
    await ref.read(authControllerProvider.notifier).logout();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _erase();
      return KeyEventResult.handled;
    }
    final character = event.character;
    if (character != null && RegExp(r'^[0-9]$').hasMatch(character)) {
      _type(character);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final wait = _lock.remainingWait;
    final waiting = wait > Duration.zero;
    final seconds = wait.inSeconds.remainder(60).toString().padLeft(2, '0');
    final time = wait.inHours > 0
        ? '${wait.inHours}:${wait.inMinutes.remainder(60).toString().padLeft(2, '0')}:$seconds'
        : '${wait.inMinutes.remainder(60)}:$seconds';
    return Material(
      color: AppColors.background,
      child: SafeArea(
        child: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.lock_rounded, size: 44, color: AppColors.neonCyan),
                      const SizedBox(height: 12),
                      Text(
                        tx(en: 'NullPeer locked', pt: 'NullPeer bloqueado', es: 'NullPeer bloqueado'),
                        style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tx(en: 'Enter your PIN', pt: 'Digite o seu PIN', es: 'Escribe tu PIN'),
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 14),
                      ),
                      const SizedBox(height: 20),
                      Semantics(
                        label: tx(
                          en: '${_digits.length} of ${_lock.length} digits',
                          pt: '${_digits.length} de ${_lock.length} dígitos',
                          es: '${_digits.length} de ${_lock.length} dígitos',
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            key: const ValueKey('lock_dots'),
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (var index = 0; index < _lock.length; index++)
                                Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 6),
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: index < _digits.length ? AppColors.neonCyan : Colors.transparent,
                                    border: Border.all(color: AppColors.neonCyan.withValues(alpha: 0.7), width: 1.5),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 40,
                        child: Center(
                          child: Text(
                            waiting
                                ? tx(
                                    en: 'Too many tries. Try again in $time.',
                                    pt: 'Muitas tentativas. Tente de novo em $time.',
                                    es: 'Demasiados intentos. Inténtalo de nuevo en $time.',
                                  )
                                : (_message ?? ''),
                            key: const ValueKey('lock_message'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: waiting ? Colors.orangeAccent : Colors.redAccent, fontSize: 13),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      IgnorePointer(
                        ignoring: waiting || _checking,
                        child: Opacity(
                          opacity: waiting ? 0.35 : 1,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              children: [
                                for (final row in const [
                                  ['1', '2', '3'],
                                  ['4', '5', '6'],
                                  ['7', '8', '9'],
                                ])
                                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final digit in row) _digitKey(digit)]),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (_biometrics)
                                      _Key(
                                        key: const ValueKey('lock_biometrics'),
                                        icon: Icons.fingerprint,
                                        semanticLabel: tx(en: 'Use biometrics', pt: 'Usar biometria', es: 'Usar biometría'),
                                        onTap: _useBiometrics,
                                      )
                                    else
                                      const SizedBox(width: 84, height: 72),
                                    _digitKey('0'),
                                    _Key(
                                      key: const ValueKey('lock_erase'),
                                      icon: Icons.backspace_outlined,
                                      semanticLabel: tx(en: 'Delete', pt: 'Apagar', es: 'Borrar'),
                                      onTap: _erase,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                        key: const ValueKey('lock_forgot'),
                        onPressed: _forgot,
                        child: Text(
                          tx(en: 'Forgot PIN', pt: 'Esqueci o PIN', es: 'Olvidé el PIN'),
                          style: const TextStyle(color: AppColors.textMuted),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _digitKey(String digit) => _Key(key: ValueKey('lock_key_$digit'), label: digit, onTap: () => _type(digit));
}

class _Key extends StatelessWidget {
  const _Key({super.key, this.label, this.icon, this.semanticLabel, required this.onTap});

  final String? label;
  final IconData? icon;
  final String? semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(6),
    child: Semantics(
      button: true,
      label: semanticLabel ?? label,
      child: ExcludeSemantics(
        child: InkResponse(
          onTap: onTap,
          radius: 40,
          child: Container(
            width: 72,
            height: 60,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.surfaceElevated, borderRadius: BorderRadius.circular(14)),
            child: label != null
                ? Text(
                    label!,
                    style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w600),
                  )
                : Icon(icon, color: AppColors.neonCyan, size: 26),
          ),
        ),
      ),
    ),
  );
}
