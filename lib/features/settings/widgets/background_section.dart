import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/background/background_connection.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/providers/chat_providers.dart';

final _batteryExemptProvider = FutureProvider.autoDispose<bool>((ref) => ref.watch(backgroundConnectionProvider).batteryExempt());
final _fullScreenProvider = FutureProvider.autoDispose<bool>((ref) => ref.watch(backgroundConnectionProvider).fullScreenAllowed());

class BackgroundSection extends ConsumerStatefulWidget {
  const BackgroundSection({super.key});

  @override
  ConsumerState<BackgroundSection> createState() => _BackgroundSectionState();
}

class _BackgroundSectionState extends ConsumerState<BackgroundSection> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(_batteryExemptProvider);
      ref.invalidate(_fullScreenProvider);
    }
  }

  Future<void> _toggle(String userId, bool value) async {
    final connection = ref.read(backgroundConnectionProvider);
    await ref.read(appPreferencesProvider).setBackgroundConnection(userId, value);
    if (value) {
      await connection.start();
    } else {
      await connection.stop();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!BackgroundConnection.supported) return const SizedBox.shrink();
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final enabled = ref.watch(appPreferencesProvider).backgroundConnection(userId);
    final exempt = ref.watch(_batteryExemptProvider).value ?? true;
    final fullScreen = ref.watch(_fullScreenProvider).value ?? true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: const ValueKey('settings_background_connection'),
          contentPadding: EdgeInsets.zero,
          value: enabled,
          activeThumbColor: AppColors.neonCyan,
          title: Text(
            tx(en: 'Stay connected in the background', pt: 'Ficar conectado em segundo plano', es: 'Mantenerse conectado en segundo plano'),
            style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            tx(
              en: 'Receive messages and calls with the app closed. Android shows a small fixed notification while this is on; you can hide it in the system notification settings.',
              pt: 'Receba mensagens e chamadas com o app fechado. O Android mostra uma notificação fixa discreta enquanto isso estiver ligado; dá para escondê-la nas configurações de notificação do sistema.',
              es: 'Recibe mensajes y llamadas con la app cerrada. Android muestra una pequeña notificación fija mientras esté activo; puedes ocultarla en los ajustes de notificaciones del sistema.',
            ),
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
          onChanged: userId.isEmpty ? null : (value) => _toggle(userId, value),
        ),
        if (enabled && !exempt)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.orangeAccent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.battery_alert_rounded, color: Colors.orangeAccent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tx(
                      en: 'Battery saving can still close the connection. Allow NullPeer to run without restrictions.',
                      pt: 'A economia de bateria ainda pode fechar a conexão. Permita que o NullPeer rode sem restrições.',
                      es: 'El ahorro de batería aún puede cerrar la conexión. Permite que NullPeer funcione sin restricciones.',
                    ),
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 12),
                  ),
                ),
                TextButton(
                  key: const ValueKey('settings_battery_exemption'),
                  onPressed: () => ref.read(backgroundConnectionProvider).requestBatteryExemption(),
                  child: Text(tx(en: 'Allow', pt: 'Permitir', es: 'Permitir')),
                ),
              ],
            ),
          ),
        if (!fullScreen)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.orangeAccent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.phone_locked_rounded, color: Colors.orangeAccent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tx(
                      en: 'To show calls in full screen on the lock screen, allow NullPeer to use full-screen notifications.',
                      pt: 'Para mostrar chamadas em tela cheia na tela de bloqueio, permita que o NullPeer use notificações em tela cheia.',
                      es: 'Para mostrar llamadas a pantalla completa en la pantalla de bloqueo, permite que NullPeer use notificaciones a pantalla completa.',
                    ),
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 12),
                  ),
                ),
                TextButton(
                  key: const ValueKey('settings_full_screen'),
                  onPressed: () => ref.read(backgroundConnectionProvider).requestFullScreen(),
                  child: Text(tx(en: 'Allow', pt: 'Permitir', es: 'Permitir')),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
