import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/theme.dart';
import '../providers/call_providers.dart';
import '../services/system_call_alert.dart';

Future<void> openEnableCalls(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EnableCallsScreen()));

Future<void> askForCallPermissionsIfNeeded(BuildContext context, WidgetRef ref) async {
  if (!SystemCallAlert.supported) return;
  final status = await ref.read(systemCallAlertProvider).permissionStatus();
  if (!status.values.contains(false) || !context.mounted) return;
  final preferences = ref.read(appPreferencesProvider);
  final last = preferences.callPermissionsAskedAt;
  final now = DateTime.now().millisecondsSinceEpoch;
  if (last > 0 && now - last < const Duration(days: 3).inMilliseconds) return;
  await preferences.setCallPermissionsAskedAt(now);
  if (context.mounted) await openEnableCalls(context);
}

class EnableCallsScreen extends ConsumerStatefulWidget {
  const EnableCallsScreen({super.key});

  @override
  ConsumerState<EnableCallsScreen> createState() => _EnableCallsScreenState();
}

class _EnableCallsScreenState extends ConsumerState<EnableCallsScreen> with WidgetsBindingObserver {
  late final SystemCallAlert _alert = ref.read(systemCallAlertProvider);
  Map<String, bool?> _status = const {};
  final Set<String> _confirmed = {};

  List<(String, IconData, String, String)> get _steps => [
    (
      'battery',
      Icons.battery_charging_full_rounded,
      tx(en: 'Run in the background', pt: 'Funcionar em segundo plano', es: 'Funcionar en segundo plano'),
      tx(
        en: 'So NullPeer can receive calls with the app closed.',
        pt: 'Para o NullPeer receber a ligação com o app fechado.',
        es: 'Para que NullPeer reciba llamadas con la app cerrada.',
      ),
    ),
    (
      'fullscreen',
      Icons.fullscreen_rounded,
      tx(en: 'Show calls full screen', pt: 'Mostrar a ligação em tela cheia', es: 'Mostrar llamadas a pantalla completa'),
      tx(
        en: 'On the screen that opens, turn on the NullPeer switch.',
        pt: 'Na tela que abrir, ligue o botão do NullPeer.',
        es: 'En la pantalla que se abre, activa el interruptor de NullPeer.',
      ),
    ),
    (
      'lockScreen',
      Icons.lock_open_rounded,
      tx(en: 'Show on the lock screen', pt: 'Mostrar na tela de bloqueio', es: 'Mostrar en la pantalla de bloqueo'),
      tx(
        en: 'Tap "Other permissions", then "Show on lock screen" and choose Allow.',
        pt: 'Toque em "Outras permissões", depois em "Mostrar na Tela de bloqueio" e escolha Permitir.',
        es: 'Toca "Otros permisos", luego "Mostrar en la pantalla de bloqueo" y elige Permitir.',
      ),
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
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
    final status = await _alert.permissionStatus();
    if (mounted) setState(() => _status = status);
  }

  bool _ready(String which) => _status[which] == true || _confirmed.contains(which);

  Iterable<(String, IconData, String, String)> get _visible => _steps.where((s) => _status.containsKey(s.$1));

  @override
  Widget build(BuildContext context) {
    final allReady = _visible.every((s) => _ready(s.$1));
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        foregroundColor: Colors.white,
        title: Text(tx(en: 'Enable calls', pt: 'Ativar ligações', es: 'Activar llamadas')),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              tx(
                en: 'For calls to show up on screen, even with the phone locked, tap each button below. Do this only once.',
                pt: 'Para as ligações aparecerem na tela, mesmo com o celular bloqueado, toque em cada botão abaixo. Faça isso só uma vez.',
                es: 'Para que las llamadas aparezcan en la pantalla, incluso con el celular bloqueado, toca cada botón de abajo. Hazlo una sola vez.',
              ),
            ),
            const SizedBox(height: 16),
            for (final s in _visible) _card(s.$1, s.$2, s.$3, s.$4),
            const SizedBox(height: 8),
            ElevatedButton(
              key: const ValueKey('enable_calls_done'),
              onPressed: () => Navigator.of(context).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: allReady ? const Color(0xFF00C853) : const Color(0xFF2A2F38),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(54),
                textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              child: Text(allReady ? tx(en: 'Done!', pt: 'Pronto!', es: '¡Listo!') : tx(en: 'Later', pt: 'Fazer depois', es: 'Más tarde')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(String which, IconData icon, String title, String description) {
    final ready = _ready(which);
    final unknown = _status[which] == null;
    return Card(
      key: ValueKey('enable_calls_$which'),
      color: AppColors.surface,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: ready ? const Color(0xFF00C853) : AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(ready ? Icons.check_circle_rounded : icon, color: ready ? const Color(0xFF00C853) : AppColors.neonCyan, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            if (!ready) ...[
              const SizedBox(height: 8),
              Text(description, style: const TextStyle(color: Colors.white70, fontSize: 15)),
              const SizedBox(height: 12),
              ElevatedButton(
                key: ValueKey('enable_calls_button_$which'),
                onPressed: () => _alert.openPermission(which),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.neonCyan,
                  foregroundColor: Colors.black,
                  minimumSize: const Size.fromHeight(48),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                child: Text(tx(en: 'Enable', pt: 'Ativar', es: 'Activar')),
              ),
              if (unknown)
                TextButton(
                  onPressed: () => setState(() => _confirmed.add(which)),
                  child: Text(
                    tx(en: 'I already did', pt: 'Já ativei', es: 'Ya lo activé'),
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
