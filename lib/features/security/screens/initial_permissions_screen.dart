import 'package:flutter/material.dart';

import '../../../core/background/background_connection.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../calls/widgets/enable_calls_screen.dart';
import '../models/app_permission.dart';
import '../services/permission_manager.dart';

class InitialPermissionsScreen extends StatefulWidget {
  const InitialPermissionsScreen({super.key, required this.manager, required this.onFinish, this.onHideNotification});

  final PermissionManager manager;
  final VoidCallback onFinish;
  final Future<bool> Function()? onHideNotification;

  @override
  State<InitialPermissionsScreen> createState() => _InitialPermissionsScreenState();
}

class _InitialPermissionsScreenState extends State<InitialPermissionsScreen> with WidgetsBindingObserver {
  Map<AppPermission, bool> _status = {};
  bool _requesting = false;
  bool _requested = false;
  bool _permanentlyDenied = false;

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
    final status = await widget.manager.status();
    final denied = await widget.manager.anyPermanentlyDenied();
    if (mounted) {
      setState(() {
        _status = status;
        _permanentlyDenied = denied;
      });
    }
  }

  Future<void> _requestAll() async {
    setState(() => _requesting = true);
    final status = await widget.manager.requestMissing();
    final denied = await widget.manager.anyPermanentlyDenied();
    if (mounted) {
      setState(() {
        _status = status;
        _requesting = false;
        _requested = true;
        _permanentlyDenied = denied;
      });
    }
  }

  bool get _allGranted => _status.isNotEmpty && _status.values.every((granted) => granted);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.verified_user_rounded, size: 44, color: AppColors.neonCyan),
                  const SizedBox(height: 12),
                  Text(
                    tx(en: 'NullPeer permissions', pt: 'Permissões do NullPeer', es: 'Permisos de NullPeer'),
                    key: const ValueKey('permissoes_titulo'),
                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tx(
                      en: 'So everything works without interruptions, we ask now, all at once, for what the app uses. You can deny any of them: the rest keeps working, and you can change it later in Settings.',
                      pt: 'Para tudo funcionar sem interrupções, pedimos agora, de uma vez, o que o app usa. Você pode negar qualquer uma: o resto continua funcionando, e dá para mudar depois em Configurações.',
                      es: 'Para que todo funcione sin interrupciones, pedimos ahora, de una vez, lo que usa la app. Puedes negar cualquiera: lo demás sigue funcionando, y puedes cambiarlo después en Ajustes.',
                    ),
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 14),
                  ),
                  const SizedBox(height: 16),
                  for (final p in AppPermission.values)
                    Container(
                      key: ValueKey('permissao_${p.keyName}'),
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          Icon(p.icon, size: 24, color: AppColors.neonCyan),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.title,
                                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 2),
                                Text(p.reason, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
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
                  if (_requested && !_allGranted)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _permanentlyDenied
                            ? tx(
                                en: 'One was denied "forever": you can only allow it in Android settings.',
                                pt: 'Alguma foi negada "para sempre": só dá para liberar nas configurações do Android.',
                                es: 'Alguno fue negado "para siempre": solo puedes permitirlo en los ajustes de Android.',
                              )
                            : tx(
                                en: 'Some were not allowed. That is fine: the app tells you when it needs one.',
                                pt: 'Algumas ficaram sem permissão. Tudo bem: o app avisa quando precisar de uma delas.',
                                es: 'Algunos quedaron sin permiso. No pasa nada: la app avisa cuando necesite uno.',
                              ),
                        key: const ValueKey('permissoes_aviso'),
                        style: const TextStyle(color: Colors.orangeAccent, fontSize: 13),
                      ),
                    ),
                  if (!_allGranted)
                    ElevatedButton.icon(
                      key: const ValueKey('permissoes_permitir_tudo'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.neonCyan,
                        foregroundColor: Colors.black,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: _requesting ? null : _requestAll,
                      icon: const Icon(Icons.check_circle_outline),
                      label: Text(tx(en: 'Allow all', pt: 'Permitir tudo', es: 'Permitir todo')),
                    ),
                  if (_permanentlyDenied)
                    TextButton(
                      key: const ValueKey('permissoes_abrir_configuracoes'),
                      onPressed: widget.manager.openSettings,
                      child: Text(tx(en: 'Open Android settings', pt: 'Abrir configurações do Android', es: 'Abrir ajustes de Android')),
                    ),
                  const SizedBox(height: 4),
                  OutlinedButton.icon(
                    key: const ValueKey('permissoes_ligacoes'),
                    onPressed: () => openEnableCalls(context),
                    icon: const Icon(Icons.phone_in_talk_rounded),
                    label: Text(
                      tx(
                        en: 'Enable calls with the screen locked',
                        pt: 'Ativar ligações com a tela bloqueada',
                        es: 'Activar llamadas con la pantalla bloqueada',
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (widget.onHideNotification != null || BackgroundConnection.supported) ...[
                    OutlinedButton.icon(
                      key: const ValueKey('permissoes_esconder_notificacao'),
                      onPressed: () => (widget.onHideNotification ?? const BackgroundConnection().openNotificationChannel)(),
                      icon: const Icon(Icons.notifications_off_outlined),
                      label: Text(
                        tx(en: 'Hide the connection notification', pt: 'Esconder a notificação de conexão', es: 'Ocultar la notificación de conexión'),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                      child: Text(
                        tx(
                          en: 'The app stays connected in the background to receive messages and calls, and Android shows a fixed notice for that. If it bothers you, open this screen and turn off the "Background connection" channel: you keep receiving everything.',
                          pt: 'O app fica conectado em segundo plano para receber mensagens e chamadas, e o Android mostra um aviso fixo por isso. Se ele incomodar, abra esta tela e desligue o canal "Conexão em segundo plano": você continua recebendo tudo.',
                          es: 'La app se mantiene conectada en segundo plano para recibir mensajes y llamadas, y Android muestra un aviso fijo por eso. Si te molesta, abre esta pantalla y desactiva el canal "Conexión en segundo plano": sigues recibiendo todo.',
                        ),
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (_allGranted)
                    FilledButton.icon(
                      key: const ValueKey('permissoes_continuar'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.neonCyan,
                        foregroundColor: Colors.black,
                        minimumSize: const Size.fromHeight(52),
                        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
                      ),
                      onPressed: widget.onFinish,
                      icon: const Icon(Icons.check_circle_outline),
                      label: Text(tx(en: 'Continue', pt: 'Continuar', es: 'Continuar')),
                    )
                  else
                    TextButton(
                      key: const ValueKey('permissoes_continuar'),
                      onPressed: widget.onFinish,
                      child: Text(
                        tx(en: 'Not now', pt: 'Agora não', es: 'Ahora no'),
                        style: const TextStyle(color: AppColors.textMuted),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
