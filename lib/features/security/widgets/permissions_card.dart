import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/background/background_connection.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../models/app_permission.dart';
import '../services/permission_manager.dart';

class PermissionsCard extends ConsumerStatefulWidget {
  const PermissionsCard({super.key, this.manager, this.onHideNotification});

  final PermissionManager? manager;
  final Future<bool> Function()? onHideNotification;

  @override
  ConsumerState<PermissionsCard> createState() => _PermissionsCardState();
}

class _PermissionsCardState extends ConsumerState<PermissionsCard> with WidgetsBindingObserver {
  late PermissionManager _manager = widget.manager ?? ref.read(permissionManagerProvider);
  Map<AppPermission, bool> _status = {};
  bool _permanentlyDenied = false;
  bool _requesting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void didUpdateWidget(PermissionsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.manager != oldWidget.manager) {
      _manager = widget.manager ?? ref.read(permissionManagerProvider);
      _refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    if (!_manager.applicable) return;
    final status = await _manager.status();
    final denied = await _manager.anyPermanentlyDenied();
    if (mounted) {
      setState(() {
        _status = status;
        _permanentlyDenied = denied;
      });
    }
  }

  Future<void> _request() async {
    setState(() => _requesting = true);
    final status = await _manager.requestMissing();
    final denied = await _manager.anyPermanentlyDenied();
    if (mounted) {
      setState(() {
        _status = status;
        _permanentlyDenied = denied;
        _requesting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_manager.applicable) return const SizedBox.shrink();
    final missing = _status.values.any((granted) => !granted);

    return Container(
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.8), width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in AppPermission.values)
            Padding(
              key: ValueKey('perm_${p.keyName}'),
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(p.icon, size: 20, color: AppColors.neonCyan),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.title, style: const TextStyle(color: Colors.white, fontSize: 13)),
                        Text(p.reason, style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                      ],
                    ),
                  ),
                  Icon(
                    _status[p] == true ? Icons.check_circle : Icons.cancel_outlined,
                    size: 20,
                    color: _status[p] == true ? AppColors.neonGreen : Colors.orangeAccent,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          if (missing && !_permanentlyDenied)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('perm_pedir'),
                onPressed: _requesting ? null : _request,
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: Text(tx(en: 'Ask for the missing ones', pt: 'Pedir as que faltam', es: 'Pedir las que faltan')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.neonCyan,
                  side: const BorderSide(color: AppColors.neonCyan),
                ),
              ),
            ),
          if (_permanentlyDenied)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('perm_configuracoes'),
                onPressed: _manager.openSettings,
                icon: const Icon(Icons.settings, size: 18),
                label: Text(tx(en: 'Open Android settings', pt: 'Abrir configurações do Android', es: 'Abrir ajustes de Android')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.neonCyan,
                  side: const BorderSide(color: AppColors.neonCyan),
                ),
              ),
            ),
          if (widget.onHideNotification != null || BackgroundConnection.supported)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('perm_esconder_notificacao'),
                onPressed: () => (widget.onHideNotification ?? const BackgroundConnection().openNotificationChannel)(),
                icon: const Icon(Icons.notifications_off_outlined, size: 18),
                label: Text(tx(en: 'Hide the connection notification', pt: 'Esconder a notificação de conexão', es: 'Ocultar la notificación de conexión')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.neonCyan,
                  side: const BorderSide(color: AppColors.neonCyan),
                ),
              ),
            ),
          if (!missing && _status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                tx(en: 'Everything allowed.', pt: 'Tudo permitido.', es: 'Todo permitido.'),
                key: const ValueKey('perm_tudo'),
                style: const TextStyle(color: AppColors.neonGreen, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}
