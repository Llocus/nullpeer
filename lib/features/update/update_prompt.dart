import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/translations.dart';
import '../../core/platform/desktop_window.dart';
import '../../core/theme.dart';
import '../auth/providers/auth_providers.dart';
import '../calls/providers/call_providers.dart';
import '../calls/providers/group_call_providers.dart';
import '../servers/providers/servers_providers.dart';
import 'update_controller.dart';
import 'update_models.dart';
import 'update_platform.dart';

class UpdatePrompt extends ConsumerStatefulWidget {
  const UpdatePrompt({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<UpdatePrompt> createState() => _UpdatePromptState();
}

class _UpdatePromptState extends ConsumerState<UpdatePrompt> {
  String? _announced;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _remind);
    DesktopWindow.visible.addListener(_finishWhileAway);
  }

  @override
  void dispose() {
    DesktopWindow.visible.removeListener(_finishWhileAway);
    _lifecycle.dispose();
    super.dispose();
  }

  bool get _inCall =>
      ref.read(callControllerProvider) != null ||
      (ref.read(groupCallControllerProvider)?.joined ?? false) ||
      (ref.read(serversHubProvider)?.voice.active ?? false);

  void _finishWhileAway() {
    if (DesktopWindow.visible.value || _inCall) return;
    if (ref.read(updateControllerProvider).phase != UpdatePhase.installed) return;
    unawaited(ref.read(updateControllerProvider.notifier).restart(hidden: true));
  }

  void _remind() {
    final state = ref.read(updateControllerProvider);
    if (state.phase != UpdatePhase.ready || state.mode != InstallMode.confirm) return;
    _announced = null;
    _react(null, ref.read(updateControllerProvider));
  }

  void _react(UpdateState? previous, UpdateState next) {
    final offer = next.offer;
    if (offer == null) return;
    final key = '${offer.release.label}-${next.phase.name}-${next.mode.name}';
    if (_announced == key) return;
    final manual = next.phase == UpdatePhase.available && !ref.read(updatePlatformProvider).canDownload;
    final mandatoryRestart = next.phase == UpdatePhase.installed && offer.mandatory;
    if (next.phase == UpdatePhase.installed) _finishWhileAway();
    if (next.phase == UpdatePhase.ready && next.mode == InstallMode.whenIdle) {
      _announced = key;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey('update_when_idle'),
          duration: const Duration(seconds: 8),
          behavior: SnackBarBehavior.floating,
          content: Text(
            tx(
              en: 'Update ${offer.release.label} is downloaded and installs when you leave the app.',
              pt: 'A atualização ${offer.release.label} foi baixada e será instalada quando você sair do app.',
              es: 'La actualización ${offer.release.label} se descargó y se instalará cuando salgas de la app.',
            ),
          ),
          action: SnackBarAction(
            label: tx(en: 'INSTALL NOW', pt: 'INSTALAR AGORA', es: 'INSTALAR AHORA'),
            onPressed: () => ref.read(updateControllerProvider.notifier).confirmInstall(),
          ),
        ),
      );
      return;
    }
    if (manual || next.phase == UpdatePhase.ready || mandatoryRestart) {
      _announced = key;
      showDialog<void>(
        context: context,
        barrierDismissible: !offer.mandatory,
        builder: (_) => UpdateDialog(offer: offer),
      );
    } else if (next.phase == UpdatePhase.installed) {
      _announced = key;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey('update_ready_snack'),
          duration: const Duration(days: 1),
          behavior: SnackBarBehavior.floating,
          showCloseIcon: true,
          content: Text(
            tx(
              en: 'Update ${offer.release.label} is ready.',
              pt: 'A atualização ${offer.release.label} está pronta.',
              es: 'La actualización ${offer.release.label} está lista.',
            ),
          ),
          action: SnackBarAction(
            label: tx(en: 'RESTART', pt: 'REINICIAR', es: 'REINICIAR'),
            onPressed: () => ref.read(updateControllerProvider.notifier).restart(),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<UpdateState>(updateControllerProvider, _react);
    ref.listen(authControllerProvider.select((auth) => auth.status), (previous, next) {
      if (previous == next || previous == AuthStatus.bootstrapping) return;
      _announced = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _react(null, ref.read(updateControllerProvider));
      });
    });
    return widget.child;
  }
}

class UpdateDialog extends ConsumerWidget {
  const UpdateDialog({super.key, required this.offer});

  final UpdateOffer offer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);
    final release = offer.release;
    final busy = state.phase == UpdatePhase.downloading;
    final done = state.phase == UpdatePhase.installed;
    final ready = state.phase == UpdatePhase.ready;
    return PopScope(
      canPop: !offer.mandatory && !busy,
      child: AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.4)),
        ),
        title: Row(
          children: [
            Icon(Icons.system_update, color: AppColors.neonCyan),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                release.title.isNotEmpty ? release.title : tx(en: 'Update available', pt: 'Atualização disponível', es: 'Actualización disponible'),
                style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${state.installed?.label ?? ''} → ${release.label}', style: TextStyle(color: AppColors.textSecondary)),
              if (offer.mandatory) ...[
                const SizedBox(height: 8),
                Text(
                  tx(
                    en: 'This update is required to keep using NullPeer.',
                    pt: 'Esta atualização é obrigatória para continuar usando o NullPeer.',
                    es: 'Esta actualización es obligatoria para seguir usando NullPeer.',
                  ),
                  style: const TextStyle(color: Colors.orangeAccent),
                ),
              ],
              if (release.changelog.isNotEmpty) ...[
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: SingleChildScrollView(
                    child: Text(release.changelog, style: TextStyle(color: AppColors.ink(0.7))),
                  ),
                ),
              ],
              if (ready) ...[
                const SizedBox(height: 12),
                Text(
                  tx(
                    en: 'The new version is already downloaded. Tap Install to finish.',
                    pt: 'A nova versão já foi baixada. Toque em Instalar para concluir.',
                    es: 'La nueva versión ya se descargó. Toca Instalar para terminar.',
                  ),
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ],
              if (ready && state.error != null) ...[const SizedBox(height: 12), Text(txError(state.error!), style: const TextStyle(color: AppColors.neonRed))],
              if (busy || done) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(value: busy && state.progress == 0 ? null : state.progress, color: AppColors.neonCyan),
              ],
              if (state.phase == UpdatePhase.failed && state.error != null) ...[
                const SizedBox(height: 12),
                Text(txError(state.error!), style: const TextStyle(color: AppColors.neonRed)),
              ],
            ],
          ),
        ),
        actions: [
          if (!offer.mandatory && !busy)
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tx(en: 'LATER', pt: 'DEPOIS', es: 'DESPUÉS')),
            ),
          FilledButton(
            key: const ValueKey('update_apply'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: Colors.black),
            onPressed: busy ? null : (done ? controller.restart : (ready ? controller.confirmInstall : controller.apply)),
            child: Text(
              done
                  ? tx(en: 'RESTART', pt: 'REINICIAR', es: 'REINICIAR')
                  : ready
                  ? tx(en: 'INSTALL', pt: 'INSTALAR', es: 'INSTALAR')
                  : tx(en: 'UPDATE', pt: 'ATUALIZAR', es: 'ACTUALIZAR'),
            ),
          ),
        ],
      ),
    );
  }
}
