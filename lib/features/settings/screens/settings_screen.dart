import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_client.dart';
import '../../../core/config/app_config.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../../widgets/app_logo.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/widgets/accessibility_button.dart';
import '../../auth/widgets/code_prompt.dart';
import '../../chat/models/presence.dart';
import '../../chat/providers/chat_providers.dart';
import '../../lock/app_lock_card.dart';
import '../widgets/audio_video_section.dart';
import '../widgets/storage_section.dart';
import '../../chat/widgets/contact_settings_dialogs.dart';
import '../../chat/widgets/history_dialogs.dart';
import '../../chat/providers/friends_providers.dart';
import '../../chat/services/friends_service.dart';
import '../../home/widgets/account_menus.dart';
import '../../profile/edit_profile_dialog.dart';
import '../../update/update_controller.dart';
import '../../update/update_platform.dart';
import '../../update/update_prompt.dart';
import '../services/account_service.dart';
import '../../calls/services/system_call_alert.dart';
import '../../calls/widgets/enable_calls_screen.dart';
import '../providers/appearance_provider.dart';
import '../widgets/language_selector.dart';
import '../../../core/background/background_connection.dart';
import '../widgets/background_section.dart';
import '../widgets/connection_section.dart';
import '../widgets/themes_section.dart';
import '../widgets/transcription_section.dart';
import '../widgets/settings_dialogs.dart';
import '../../security/services/permission_manager.dart';
import '../../security/widgets/permissions_card.dart';
import '../../security/widgets/app_health_card.dart';

final accountServiceProvider = Provider<AccountService>((ref) => AccountService(ref.watch(apiClientProvider)));

enum SettingsTab { account, devices, privacy, chats, notifications, audio, security, themes, appearance, version }

extension on SettingsTab {
  IconData get icon => switch (this) {
    SettingsTab.account => Icons.person,
    SettingsTab.devices => Icons.devices,
    SettingsTab.privacy => Icons.lock,
    SettingsTab.chats => Icons.chat_bubble,
    SettingsTab.notifications => Icons.notifications,
    SettingsTab.audio => Icons.headset_mic,
    SettingsTab.security => Icons.shield,
    SettingsTab.themes => Icons.brush,
    SettingsTab.appearance => Icons.tune,
    SettingsTab.version => Icons.system_update,
  };

  IconData get outlined => switch (this) {
    SettingsTab.account => Icons.person_outline,
    SettingsTab.devices => Icons.devices_outlined,
    SettingsTab.privacy => Icons.lock_outline,
    SettingsTab.chats => Icons.chat_bubble_outline,
    SettingsTab.notifications => Icons.notifications_none,
    SettingsTab.audio => Icons.headset_mic_outlined,
    SettingsTab.security => Icons.shield_outlined,
    SettingsTab.themes => Icons.brush_outlined,
    SettingsTab.appearance => Icons.tune_outlined,
    SettingsTab.version => Icons.system_update_outlined,
  };

  String get navLabel => switch (this) {
    SettingsTab.account => tx(en: 'My account', pt: 'Minha Conta', es: 'Mi cuenta'),
    SettingsTab.devices => tx(en: 'Devices', pt: 'Dispositivos', es: 'Dispositivos'),
    SettingsTab.privacy => tx(en: 'Privacy', pt: 'Privacidade', es: 'Privacidad'),
    SettingsTab.chats => tx(en: 'Chats', pt: 'Conversas', es: 'Conversaciones'),
    SettingsTab.notifications => tx(en: 'Notifications', pt: 'Notificações', es: 'Notificaciones'),
    SettingsTab.audio => tx(en: 'Voice & video', pt: 'Voz e vídeo', es: 'Voz y vídeo'),
    SettingsTab.security => tx(en: 'Security & keys', pt: 'Segurança & Chaves', es: 'Seguridad y claves'),
    SettingsTab.themes => tx(en: 'Themes', pt: 'Temas', es: 'Temas'),
    SettingsTab.appearance => tx(en: 'Appearance', pt: 'Aparência', es: 'Apariencia'),
    SettingsTab.version => tx(en: 'Version', pt: 'Versão', es: 'Versión'),
  };

  String get pillLabel => switch (this) {
    SettingsTab.account => tx(en: 'Account', pt: 'Conta', es: 'Cuenta'),
    SettingsTab.security => tx(en: 'Security', pt: 'Segurança', es: 'Seguridad'),
    _ => navLabel,
  };

  String get title => switch (this) {
    SettingsTab.account => tx(en: 'My account', pt: 'Minha Conta', es: 'Mi cuenta'),
    SettingsTab.devices => tx(en: 'Connected devices', pt: 'Dispositivos Conectados', es: 'Dispositivos conectados'),
    SettingsTab.privacy => tx(en: 'Privacy & blocked', pt: 'Privacidade & Bloqueados', es: 'Privacidad y bloqueados'),
    SettingsTab.chats => tx(en: 'Chats', pt: 'Conversas', es: 'Conversaciones'),
    SettingsTab.notifications => tx(en: 'Notifications', pt: 'Notificações', es: 'Notificaciones'),
    SettingsTab.audio => tx(en: 'Voice & video', pt: 'Voz e vídeo', es: 'Voz y vídeo'),
    SettingsTab.security => tx(en: 'Security & encryption', pt: 'Segurança & Criptografia', es: 'Seguridad y cifrado'),
    SettingsTab.themes => tx(en: 'Themes & customization', pt: 'Temas & Personalização', es: 'Temas y personalización'),
    SettingsTab.appearance => tx(en: 'Appearance & interface', pt: 'Aparência & Interface', es: 'Apariencia e interfaz'),
    SettingsTab.version => tx(en: 'Version & updates', pt: 'Versão & Atualizações', es: 'Versión y actualizaciones'),
  };

  String get sectionTitle => switch (this) {
    SettingsTab.account => tx(en: 'My account & profile', pt: 'Minha Conta & Perfil', es: 'Mi cuenta y perfil'),
    SettingsTab.devices => tx(en: 'Connected devices', pt: 'Dispositivos Conectados', es: 'Dispositivos conectados'),
    SettingsTab.privacy => tx(en: 'Privacy & presence', pt: 'Privacidade & Presença', es: 'Privacidad y presencia'),
    SettingsTab.chats => tx(en: 'Chats', pt: 'Conversas', es: 'Conversaciones'),
    SettingsTab.notifications => tx(en: 'Notifications', pt: 'Notificações', es: 'Notificaciones'),
    SettingsTab.audio => tx(en: 'Voice & video', pt: 'Voz e vídeo', es: 'Voz y vídeo'),
    SettingsTab.security => tx(en: 'Security & keys', pt: 'Segurança & Chaves', es: 'Seguridad y claves'),
    SettingsTab.themes => tx(en: 'Themes', pt: 'Temas', es: 'Temas'),
    SettingsTab.appearance => tx(en: 'App appearance', pt: 'Aparência do Aplicativo', es: 'Apariencia de la app'),
    SettingsTab.version => tx(en: 'Version', pt: 'Versão', es: 'Versión'),
  };

  String get sectionSubtitle => switch (this) {
    SettingsTab.account => tx(
      en: 'Your profile, status note and presence',
      pt: 'Seus dados de perfil, frase de status e presença',
      es: 'Tu perfil, nota de estado y presencia',
    ),
    SettingsTab.devices => tx(
      en: 'Active sessions and access management',
      pt: 'Sessões ativas e gerenciamento de acessos',
      es: 'Sesiones activas y gestión de accesos',
    ),
    SettingsTab.privacy => tx(en: 'Control what others see about you', pt: 'Controle o que os outros veem sobre você', es: 'Controla lo que otros ven de ti'),
    SettingsTab.chats => tx(en: 'How messages behave', pt: 'Como as mensagens se comportam', es: 'Cómo se comportan los mensajes'),
    SettingsTab.audio => tx(
      en: 'Microphone, speaker, noise removal and camera',
      pt: 'Microfone, alto-falante, remoção de ruído e câmera',
      es: 'Micrófono, altavoz, eliminación de ruido y cámara',
    ),
    SettingsTab.notifications => tx(
      en: 'Message alerts and call ringtones',
      pt: 'Alertas de mensagens e toques de chamada',
      es: 'Alertas de mensajes y tonos de llamada',
    ),
    SettingsTab.security => tx(
      en: 'Password, two-step verification and sessions',
      pt: 'Senha, verificação em duas etapas e sessões',
      es: 'Contraseña, verificación en dos pasos y sesiones',
    ),
    SettingsTab.themes => tx(
      en: 'Light and dark themes, colors, fonts, chat backgrounds and video player',
      pt: 'Temas claros e escuros, cores, fontes, fundos de conversa e player de vídeo',
      es: 'Temas claros y oscuros, colores, fuentes, fondos de chat y reproductor',
    ),
    SettingsTab.appearance => tx(en: 'Accessibility and language', pt: 'Acessibilidade e idioma', es: 'Accesibilidad e idioma'),
    SettingsTab.version => tx(en: 'Installed version and updates', pt: 'Versão instalada e atualizações', es: 'Versión instalada y actualizaciones'),
  };

  Color get accent => switch (this) {
    SettingsTab.account => AppColors.cyanSecondary,
    SettingsTab.security => AppColors.neonGreen,
    SettingsTab.notifications => Colors.amberAccent,
    _ => AppColors.neonCyan,
  };
}

void _notify(BuildContext context, String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.onClose});

  final VoidCallback? onClose;

  static const desktopBreakpoint = 850.0;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  SettingsTab _tab = SettingsTab.account;
  final _scroll = ScrollController();
  final Map<SettingsTab, GlobalKey> _anchors = {for (final tab in SettingsTab.values) tab: GlobalKey()};

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _content(SettingsTab tab, {required bool desktop}) => switch (tab) {
    SettingsTab.account => _AccountTab(showLogout: desktop),
    SettingsTab.devices => const _DevicesTab(),
    SettingsTab.privacy => const _PrivacyTab(),
    SettingsTab.chats => const _ChatsTab(),
    SettingsTab.notifications => const _NotificationsTab(),
    SettingsTab.audio => const _AudioTab(),
    SettingsTab.security => const _SecurityTab(),
    SettingsTab.themes => const ThemesTab(),
    SettingsTab.appearance => const _AppearanceTab(),
    SettingsTab.version => const _VersionTab(),
  };

  void _jump(SettingsTab tab) {
    setState(() => _tab = tab);
    final target = _anchors[tab]?.currentContext;
    if (target != null) Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(authControllerProvider.select((auth) => auth.session));
    if (session == null) return const SizedBox.shrink();
    final desktop = MediaQuery.sizeOf(context).width >= SettingsScreen.desktopBreakpoint;
    return Container(color: AppColors.mainBackground, child: desktop ? _desktop() : _mobile());
  }

  Widget _navItem(SettingsTab tab) {
    final selected = _tab == tab;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: InkWell(
        key: ValueKey('settings_nav_${tab.name}'),
        onTap: () => setState(() => _tab = tab),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: selected ? AppColors.bubbleFriend : Colors.transparent, borderRadius: BorderRadius.circular(6)),
          child: Row(
            children: [
              Icon(selected ? tab.icon : tab.outlined, color: selected ? AppColors.textPrimary : AppColors.textMuted, size: 19),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tab.navLabel,
                  style: TextStyle(
                    color: selected ? AppColors.textPrimary : AppColors.textMuted,
                    fontWeight: selected ? FontWeight.bold : FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _navHeader(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
    child: Text(
      title,
      style: TextStyle(color: AppColors.textSecondary, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 0.8),
    ),
  );

  Widget _desktop() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 250,
          decoration: BoxDecoration(
            color: AppColors.sidePanel,
            border: Border(right: BorderSide(color: AppColors.border, width: 0.8)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: AppColors.border, width: 0.8)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.settings, color: AppColors.neonCyan, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        tx(en: 'Settings', pt: 'Configurações', es: 'Configuración'),
                        style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 17, letterSpacing: 0.3),
                      ),
                    ),
                    if (widget.onClose != null)
                      IconButton(
                        key: const ValueKey('settings_close'),
                        tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                        icon: Icon(Icons.close, color: AppColors.textMuted, size: 18),
                        onPressed: widget.onClose,
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                  children: [
                    _navHeader(tx(en: 'USER SETTINGS', pt: 'CONFIGURAÇÕES DO USUÁRIO', es: 'AJUSTES DE USUARIO')),
                    for (final tab in [SettingsTab.account, SettingsTab.devices, SettingsTab.privacy, SettingsTab.chats, SettingsTab.security]) _navItem(tab),
                    const SizedBox(height: 14),
                    _navHeader(tx(en: 'APP SETTINGS', pt: 'CONFIGURAÇÕES DO APP', es: 'AJUSTES DE LA APP')),
                    _navItem(SettingsTab.notifications),
                    _navItem(SettingsTab.audio),
                    _navItem(SettingsTab.themes),
                    _navItem(SettingsTab.appearance),
                    _navItem(SettingsTab.version),
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                      child: Divider(color: AppColors.border, height: 1),
                    ),
                    InkWell(
                      key: const ValueKey('settings_logout'),
                      onTap: () => confirmLogout(context, ref),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Row(
                          children: [
                            const Icon(Icons.logout, color: AppColors.neonRed, size: 19),
                            const SizedBox(width: 12),
                            Text(
                              tx(en: 'Disconnect', pt: 'Desconectar', es: 'Desconectar'),
                              style: const TextStyle(color: AppColors.neonRed, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: AppColors.border, width: 0.5)),
                ),
                child: Row(
                  children: [
                    const AppLogo(size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        tx(en: 'NullPeer\nEnd-to-end encrypted', pt: 'NullPeer\nCriptografia de ponta a ponta', es: 'NullPeer\nCifrado de extremo a extremo'),
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: AppColors.border, width: 0.8)),
                ),
                child: Row(
                  children: [
                    Icon(_tab.icon, color: AppColors.neonCyan, size: 22),
                    const SizedBox(width: 10),
                    Text(
                      _tab.title,
                      style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 18),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
                  child: Center(
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 800), child: _content(_tab, desktop: true)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pill(SettingsTab tab) {
    final selected = _tab == tab;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        key: ValueKey('settings_pill_${tab.name}'),
        onTap: () => _jump(tab),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? AppColors.neonCyan.withValues(alpha: 0.15) : AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? AppColors.neonCyan : AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(tab.icon, color: selected ? AppColors.neonCyan : AppColors.textMuted, size: 15),
              const SizedBox(width: 6),
              Text(
                tab.pillLabel,
                style: TextStyle(
                  color: selected ? AppColors.textPrimary : AppColors.textMuted,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mobile() {
    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            color: AppColors.sidePanel,
            border: Border(bottom: BorderSide(color: AppColors.border, width: 0.8)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(children: [for (final tab in SettingsTab.values) _pill(tab)]),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final tab in SettingsTab.values) ...[
                  KeyedSubtree(
                    key: _anchors[tab],
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _CategoryHeader(icon: tab.icon, title: tab.sectionTitle, subtitle: tab.sectionSubtitle, color: tab.accent),
                        _content(tab, desktop: false),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                const SizedBox(height: 8),
                _CategoryHeader(
                  icon: Icons.manage_accounts_rounded,
                  title: tx(en: 'Account management', pt: 'Gerenciamento de Contas', es: 'Gestión de cuentas'),
                  subtitle: tx(
                    en: 'Switch profile or log out of this device',
                    pt: 'Trocar de perfil ou desconectar deste aparelho',
                    es: 'Cambiar de perfil o cerrar sesión en este dispositivo',
                  ),
                ),
                const _SwitchAccountCard(),
                const _LogoutCard(),
                const SizedBox(height: 36),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader({required this.icon, required this.title, required this.subtitle, Color? color}) : _color = color;

  final IconData icon;
  final String title;
  final String subtitle;
  final Color? _color;

  Color get color => _color ?? AppColors.neonCyan;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.bold, letterSpacing: 0.2),
                ),
                Text(subtitle, style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(
      title,
      style: TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.8),
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = const EdgeInsets.all(16), this.borderColor});

  final Widget child;
  final EdgeInsets padding;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Material(
      color: AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor ?? AppColors.border.withValues(alpha: 0.8), width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({super.key, required this.title, required this.subtitle, required this.value, required this.onChanged});

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
              ],
            ),
          ),
          Switch(
            value: value,
            activeThumbColor: AppColors.neonCyan,
            activeTrackColor: AppColors.neonCyan.withValues(alpha: 0.3),
            inactiveThumbColor: AppColors.textSecondary,
            inactiveTrackColor: Colors.black26,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _CopyRow extends StatelessWidget {
  const _CopyRow({required this.label, required this.value, this.description});

  final String label;
  final String value;
  final String? description;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 13, fontWeight: FontWeight.bold),
              ),
              if (description != null) ...[const SizedBox(height: 2), Text(description!, style: TextStyle(color: AppColors.textSecondary, fontSize: 11))],
            ],
          ),
        ),
        IconButton(
          icon: Icon(Icons.copy, size: 16, color: AppColors.neonCyan),
          tooltip: tx(en: 'Copy $label', pt: 'Copiar $label', es: 'Copiar $label'),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: value));
            _notify(context, tx(en: '$label copied!', pt: '$label copiado!', es: '¡$label copiado!'));
          },
        ),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap, Color? color, this.trailing})
    : _color = color;

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Color? _color;

  Color get color => _color ?? AppColors.neonCyan;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color),
      title: Text(
        title,
        style: TextStyle(color: _color == null ? AppColors.textPrimary : color, fontWeight: FontWeight.bold, fontSize: 14),
      ),
      subtitle: Text(subtitle, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
      trailing: trailing ?? Icon(Icons.chevron_right, color: color),
      onTap: onTap,
    );
  }
}

class _SwitchAccountCard extends StatelessWidget {
  const _SwitchAccountCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: _Card(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        borderColor: AppColors.neonCyan.withValues(alpha: 0.35),
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.switch_account_rounded, color: AppColors.neonCyan),
          title: Text(
            tx(en: 'Switch profile', pt: 'Trocar de Perfil', es: 'Cambiar de perfil'),
            style: TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.bold, fontSize: 14),
          ),
          subtitle: Text(
            tx(
              en: 'Switch to another saved account by entering only the password.',
              pt: 'Alternar para outra conta salva inserindo apenas a senha.',
              es: 'Cambia a otra cuenta guardada ingresando solo la contraseña.',
            ),
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
          trailing: Icon(Icons.chevron_right, color: AppColors.neonCyan),
          onTap: () => showAccountSwitcher(context),
        ),
      ),
    );
  }
}

class _LogoutCard extends ConsumerWidget {
  const _LogoutCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Card(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      borderColor: AppColors.neonRed.withValues(alpha: 0.4),
      child: ListTile(
        key: const ValueKey('settings_logout_card'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.logout, color: AppColors.neonRed),
        title: Text(
          tx(en: 'Log out of account', pt: 'Desconectar da Conta', es: 'Cerrar sesión de la cuenta'),
          style: const TextStyle(color: AppColors.neonRed, fontWeight: FontWeight.bold, fontSize: 14),
        ),
        subtitle: Text(
          tx(
            en: 'Log out of this device safely. You can log in again later.',
            pt: 'Sair deste aparelho com segurança. Você poderá entrar novamente depois.',
            es: 'Cierra sesión en este dispositivo de forma segura. Podrás volver a entrar después.',
          ),
          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right, color: AppColors.neonRed),
        onTap: () => confirmLogout(context, ref),
      ),
    );
  }
}

class _AccountTab extends ConsumerWidget {
  const _AccountTab({required this.showLogout});

  final bool showLogout;

  Future<void> _editUniqueName(BuildContext context, WidgetRef ref) async {
    try {
      final status = await ref.read(authServiceProvider).uniqueName();
      if (context.mounted) {
        await showDialog<bool>(
          context: context,
          builder: (_) => UniqueNameDialog(status: status),
        );
      }
    } on ApiException catch (error) {
      if (context.mounted) _notify(context, txError(error.errorCode));
    }
  }

  Future<void> _editEmail(BuildContext context, WidgetRef ref, {required String currentEmail}) async {
    final success = await showDialog<bool>(
      context: context,
      builder: (_) => _EmailDialog(currentEmail: currentEmail),
    );
    if (success == true && context.mounted) {
      _notify(context, tx(en: 'Email updated successfully!', pt: 'E-mail atualizado com sucesso!', es: '¡Correo actualizado con éxito!'));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authControllerProvider.select((auth) => auth.session))!;
    final own = ref.watch(ownIdentityProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(tx(en: 'MY PROFILE', pt: 'MEU PERFIL', es: 'MI PERFIL')),
        _Card(
          child: Column(
            children: [
              Row(
                children: [
                  AppAvatar(photo: own.profile.photoBytes, name: own.name, radius: 34, presence: own.presence, statusBorderColor: AppColors.surfaceElevated),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          own.name,
                          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 18),
                        ),
                        const SizedBox(height: 2),
                        Text(own.handle, style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
                        if (own.profile.note.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            own.profile.note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppColors.ink(0.7), fontSize: 12, fontStyle: FontStyle.italic),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('settings_edit_profile'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.cyanSecondary,
                    side: BorderSide(color: AppColors.cyanSecondary, width: 1.2),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  icon: const Icon(Icons.edit, size: 16),
                  label: Text(
                    tx(en: 'Edit profile', pt: 'Editar perfil', es: 'Editar perfil'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  onPressed: () => showEditProfileDialog(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SectionHeader(tx(en: 'HOW YOU APPEAR TO FRIENDS', pt: 'COMO VOCÊ APARECE PARA OS AMIGOS', es: 'CÓMO TE VEN LOS AMIGOS')),
        _Card(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              for (final status in [PresenceStatus.online, PresenceStatus.away, PresenceStatus.busy, PresenceStatus.invisible]) ...[
                if (status != PresenceStatus.online) const SizedBox(width: 4),
                Expanded(
                  child: _StatusOption(status: status, selected: own.presence == status),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SectionHeader(tx(en: 'YOUR ACCOUNT INFO', pt: 'INFORMAÇÕES DA SUA CONTA', es: 'INFORMACIÓN DE TU CUENTA')),
        _Card(
          child: Column(
            children: [
              _CopyRow(
                label: tx(en: 'Your NullPeer ID', pt: 'Seu ID NullPeer', es: 'Tu ID de NullPeer'),
                value: session.handle,
                description: tx(
                  en: 'Share this ID so friends can add you',
                  pt: 'Compartilhe esse ID para amigos te adicionarem',
                  es: 'Comparte este ID para que tus amigos te añadan',
                ),
              ),
              Divider(color: AppColors.border, height: 20),
              _CopyRow(
                label: tx(en: 'Secret login ID', pt: 'ID de Login Secreto', es: 'ID de inicio secreto'),
                value: session.loginId,
                description: tx(
                  en: 'Never share it: it is used to sign in',
                  pt: 'Nunca compartilhe: ele é usado para entrar',
                  es: 'Nunca lo compartas: se usa para iniciar sesión',
                ),
              ),
              Divider(color: AppColors.border, height: 20),
              ListTile(
                key: const ValueKey('settings_email_tile'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.email_outlined, color: AppColors.neonCyan),
                title: Text(
                  tx(en: 'Email', pt: 'E-mail', es: 'Correo electrónico'),
                  style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
                ),
                subtitle: Text(
                  session.email.isEmpty
                      ? tx(en: 'Not registered (tap to add)', pt: 'Não cadastrado (toque para adicionar)', es: 'No registrado (toca para agregar)')
                      : session.email,
                  key: const ValueKey('settings_email_value'),
                  style: TextStyle(color: session.email.isEmpty ? AppColors.statusAway : AppColors.textMuted, fontSize: 12),
                ),
                trailing: Icon(Icons.chevron_right, color: AppColors.textMuted),
                onTap: () => _editEmail(context, ref, currentEmail: session.email),
              ),
              Divider(color: AppColors.border, height: 20),
              ListTile(
                key: const ValueKey('settings_unique_name'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.alternate_email, color: AppColors.neonCyan),
                title: Text(
                  tx(en: 'Unique name', pt: 'Nome único', es: 'Nombre único'),
                  style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
                ),
                subtitle: Text(
                  session.uniqueName.isEmpty ? tx(en: 'None reserved', pt: 'Nenhum reservado', es: 'Ninguno reservado') : '@${session.uniqueName}',
                  key: const ValueKey('unique_name_value'),
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                trailing: Icon(Icons.chevron_right, color: AppColors.textMuted),
                onTap: () => _editUniqueName(context, ref),
              ),
            ],
          ),
        ),
        if (showLogout) ...[
          const SizedBox(height: 24),
          _SectionHeader(tx(en: 'SESSION MANAGEMENT', pt: 'GERENCIAMENTO DA SESSÃO', es: 'GESTIÓN DE LA SESIÓN')),
          const _SwitchAccountCard(),
          const _LogoutCard(),
        ],
      ],
    );
  }
}

class _EmailDialog extends ConsumerStatefulWidget {
  const _EmailDialog({required this.currentEmail});

  final String currentEmail;

  @override
  ConsumerState<_EmailDialog> createState() => _EmailDialogState();
}

class _EmailDialogState extends ConsumerState<_EmailDialog> {
  final _emailController = TextEditingController();
  final _otpController = TextEditingController();
  bool _codeSent = false;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _requestCode() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = tx(en: 'Enter a valid email address.', pt: 'Digite um e-mail válido.', es: 'Ingresa un correo válido.'));
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final success = await ref.read(authControllerProvider.notifier).requestEmailOtp(email);
      if (!mounted) return;
      if (success) {
        setState(() {
          _codeSent = true;
          _loading = false;
        });
      } else {
        final err = ref.read(authControllerProvider).error;
        setState(() {
          _error = err != null ? txError(err) : tx(en: 'Failed to send code.', pt: 'Falha ao enviar código.', es: 'Error al enviar código.');
          _loading = false;
        });
      }
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _confirm() async {
    final email = _emailController.text.trim();
    final otp = _otpController.text.trim();
    if (otp.length < 6) {
      setState(() => _error = tx(en: 'Enter the 6-digit code.', pt: 'Digite o código de 6 dígitos.', es: 'Ingresa el código de 6 dígitos.'));
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ref.read(authControllerProvider.notifier).updateEmail(newEmail: email, otp: otp);
      if (!mounted) return;
      if (result != null) {
        Navigator.pop(context, true);
      } else {
        final err = ref.read(authControllerProvider).error;
        setState(() {
          _error = err != null
              ? txError(err)
              : tx(en: 'Invalid verification code.', pt: 'Código de verificação inválido.', es: 'Código de verificación inválido.');
          _loading = false;
        });
      }
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.currentEmail.isEmpty;
    return AlertDialog(
      backgroundColor: AppColors.dialogBackground,
      title: Text(
        isNew ? tx(en: 'Register email', pt: 'Cadastrar e-mail', es: 'Registrar correo') : tx(en: 'Change email', pt: 'Trocar e-mail', es: 'Cambiar correo'),
        style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isNew) ...[
              Text(
                tx(en: 'Current email: ${widget.currentEmail}', pt: 'E-mail atual: ${widget.currentEmail}', es: 'Correo actual: ${widget.currentEmail}'),
                style: TextStyle(color: AppColors.neonCyan, fontSize: 13, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 10),
            ],
            Text(
              isNew
                  ? tx(
                      en: 'Link an email to recover your account if you lose your password.',
                      pt: 'Vincule um e-mail para recuperar sua conta se perder sua senha.',
                      es: 'Vincula un correo para recuperar tu cuenta si pierdes tu contraseña.',
                    )
                  : tx(
                      en: 'Enter your new email address. A 6-digit verification code will be sent.',
                      pt: 'Digite seu novo e-mail. Um código de 6 dígitos será enviado.',
                      es: 'Ingresa tu nuevo correo. Se enviará un código de 6 dígitos.',
                    ),
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('email_input_field'),
              controller: _emailController,
              enabled: !_codeSent && !_loading,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: isNew ? tx(en: 'Email', pt: 'E-mail', es: 'Correo') : tx(en: 'New email', pt: 'Novo e-mail', es: 'Nuevo correo'),
                prefixIcon: const Icon(Icons.email_outlined, size: 20),
              ),
            ),
            if (_codeSent) ...[
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('email_otp_field'),
                controller: _otpController,
                enabled: !_loading,
                keyboardType: TextInputType.number,
                maxLength: 6,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: tx(en: 'Verification code (6 digits)', pt: 'Código de verificação (6 dígitos)', es: 'Código de verificación (6 dígitos)'),
                  prefixIcon: const Icon(Icons.key, size: 20),
                ),
                onSubmitted: (_) => _confirm(),
              ),
              const SizedBox(height: 8),
              const EmailSpamHint(),
            ],
            if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: const TextStyle(color: AppColors.neonRed, fontSize: 12))],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        if (!_codeSent)
          FilledButton(
            key: const ValueKey('email_request_otp'),
            onPressed: _loading ? null : _requestCode,
            child: _loading
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                : Text(tx(en: 'Send code', pt: 'Enviar código', es: 'Enviar código')),
          )
        else
          FilledButton(
            key: const ValueKey('email_confirm_btn'),
            onPressed: _loading ? null : _confirm,
            child: _loading
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                : Text(tx(en: 'Confirm', pt: 'Confirmar', es: 'Confirmar')),
          ),
      ],
    );
  }
}

class _StatusOption extends ConsumerWidget {
  const _StatusOption({required this.status, required this.selected});

  final PresenceStatus status;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InkWell(
      key: ValueKey('settings_status_${status.name}'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => ref.read(chatControllerProvider.notifier).setPresence(status),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink(0.1) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? status.color : Colors.transparent),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatusDot(status: status, borderColor: Colors.transparent),
            const SizedBox(height: 4),
            Text(
              status.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? AppColors.textPrimary : AppColors.textMuted,
                fontSize: 11,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DevicesTab extends ConsumerStatefulWidget {
  const _DevicesTab();

  @override
  ConsumerState<_DevicesTab> createState() => _DevicesTabState();
}

class _DevicesTabState extends ConsumerState<_DevicesTab> {
  List<DeviceInfo>? _devices;
  String _currentDevice = '';
  bool _failed = false;

  AccountService get _account => ref.read(accountServiceProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final session = ref.read(authControllerProvider).session!;
      final identity = await ref.read(sessionStoreProvider).identityFor(session);
      final devices = await _account.devices();
      if (!mounted) return;
      setState(() {
        _failed = false;
        _currentDevice = identity.deviceId;
        _devices = devices;
      });
    } on ApiException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _apply(Future<void> Function() action) async {
    try {
      await action();
    } on ApiException catch (error) {
      if (mounted) _notify(context, txError(error.errorCode));
    }
    await _load();
  }

  static IconData _platformIcon(String id) => switch (id.split('_').first) {
    'and' || 'ios' => Icons.smartphone,
    'web' => Icons.language,
    _ => Icons.computer,
  };

  static String _platformName(DeviceInfo device) {
    if (device.platform.isNotEmpty) return device.platform;
    return switch (device.name.split('_').first) {
      'and' => 'Android',
      'ios' => 'iOS',
      'web' => 'Web',
      'lin' => 'Linux',
      'win' => 'Windows',
      'mac' => 'macOS',
      _ => device.name,
    };
  }

  @override
  Widget build(BuildContext context) {
    final devices = _devices;
    if (_failed) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: TextButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh),
          label: Text(tx(en: 'Could not load. Try again', pt: 'Não foi possível carregar. Tentar de novo', es: 'No se pudo cargar. Reintentar')),
        ),
      );
    }
    if (devices == null) {
      return Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(color: AppColors.neonCyan)),
      );
    }
    final format = MaterialLocalizations.of(context);
    final current = devices.where((device) => device.id == _currentDevice);
    final others = devices.where((device) => device.id != _currentDevice).toList();
    Widget tile(DeviceInfo device, {required bool isCurrent}) => ListTile(
      key: ValueKey('device_${device.id}'),
      contentPadding: EdgeInsets.zero,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: AppColors.neonCyan.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
        child: Icon(_platformIcon(device.name), color: AppColors.neonCyan, size: 20),
      ),
      title: Text(
        _platformName(device),
        style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 14),
      ),
      subtitle: Text(
        isCurrent
            ? tx(en: 'This device • Online', pt: 'Este dispositivo • Online', es: 'Este dispositivo • En línea')
            : '${device.online ? tx(en: 'Online', pt: 'Online', es: 'En línea') : tx(en: 'Last active', pt: 'Último acesso', es: 'Último acceso')} • ${format.formatMediumDate(device.lastActiveAt)}',
        style: TextStyle(color: isCurrent || device.online ? AppColors.neonGreen : AppColors.textMuted, fontSize: 11),
      ),
      trailing: isCurrent
          ? null
          : IconButton(
              tooltip: tx(en: 'Disconnect device', pt: 'Desconectar dispositivo', es: 'Desconectar dispositivo'),
              icon: const Icon(Icons.logout, color: AppColors.neonRed, size: 20),
              onPressed: () => _apply(() => _account.removeDevice(device.id)),
            ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(tx(en: 'THIS DEVICE', pt: 'ESTE DISPOSITIVO', es: 'ESTE DISPOSITIVO')),
        _Card(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [for (final device in current) tile(device, isCurrent: true)]),
        ),
        const SizedBox(height: 18),
        _SectionHeader(tx(en: 'OTHER DEVICES (${others.length})', pt: 'OUTROS DISPOSITIVOS (${others.length})', es: 'OTROS DISPOSITIVOS (${others.length})')),
        _Card(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: others.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    tx(
                      en: 'No other device is connected to your account.',
                      pt: 'Nenhum outro dispositivo está conectado à sua conta.',
                      es: 'Ningún otro dispositivo está conectado a tu cuenta.',
                    ),
                    style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                  ),
                )
              : Column(
                  children: [
                    for (final device in others) tile(device, isCurrent: false),
                    Divider(color: AppColors.border),
                    TextButton.icon(
                      key: const ValueKey('settings_remove_other_devices'),
                      style: TextButton.styleFrom(foregroundColor: AppColors.neonRed),
                      onPressed: () => _apply(() => _account.removeOtherDevices(_currentDevice)),
                      icon: const Icon(Icons.phonelink_erase),
                      label: Text(
                        tx(en: 'Disconnect all other devices', pt: 'Desconectar todos os outros dispositivos', es: 'Desconectar los otros dispositivos'),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _PrivacyTab extends ConsumerStatefulWidget {
  const _PrivacyTab();

  @override
  ConsumerState<_PrivacyTab> createState() => _PrivacyTabState();
}

class _PrivacyTabState extends ConsumerState<_PrivacyTab> {
  String? _mode;
  bool? _loginByHandle;
  List<BlockedUser> _blocked = const [];

  FriendsService get _friends => ref.read(friendsServiceProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final mode = await _friends.requestMode();
      final loginByHandle = await ref.read(authServiceProvider).loginByHandleEnabled();
      final blocked = await _friends.blocked();
      if (!mounted) return;
      setState(() {
        _mode = mode;
        _loginByHandle = loginByHandle;
        _blocked = blocked;
      });
    } on ApiException catch (error) {
      if (mounted) _notify(context, txError(error.errorCode));
    }
  }

  Future<void> _apply(Future<void> Function() action) async {
    try {
      await action();
    } on ApiException catch (error) {
      if (mounted) _notify(context, txError(error.errorCode));
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final preferences = ref.watch(appPreferencesProvider);
    return StatefulBuilder(
      builder: (context, setLocal) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(tx(en: 'PRIVACY PREFERENCES', pt: 'PREFERÊNCIAS DE PRIVACIDADE', es: 'PREFERENCIAS DE PRIVACIDAD')),
          _Card(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SwitchTile(
                  key: const ValueKey('settings_read_receipts'),
                  title: tx(en: 'Read receipts', pt: 'Confirmação de Leitura', es: 'Confirmación de lectura'),
                  subtitle: tx(
                    en: 'Tells friends when you read their message (the two blue ticks). Off: they cannot tell whether you read it.',
                    pt: 'Avisa os amigos quando você leu a mensagem deles (os dois tracinhos azuis). Desligado, eles não sabem se você leu.',
                    es: 'Avisa a tus amigos cuando leíste su mensaje (las dos marcas azules). Apagado: no saben si lo leíste.',
                  ),
                  value: preferences.readReceipts(userId),
                  onChanged: (value) async {
                    await ref.read(chatControllerProvider.notifier).setReadReceipts(value);
                    setLocal(() {});
                  },
                ),
                Divider(color: AppColors.border, height: 20),
                _SwitchTile(
                  key: const ValueKey('settings_google_emoji_mix'),
                  title: tx(en: 'Google emoji mixes', pt: 'Misturas de emoji do Google', es: 'Mezclas de emoji de Google'),
                  subtitle: tx(
                    en: 'Shows Emoji Kitchen mixes when you type one or two emojis. The images come from Google, which sees which emojis you mix. Whoever receives them does not contact Google. Off: only NullPeer mixes, made on your device.',
                    pt: 'Mostra as misturas do Emoji Kitchen quando você digita um ou dois emojis. As imagens vêm do Google, que vê quais emojis você mistura. Quem recebe não fala com o Google. Desligado: só as misturas do NullPeer, feitas no seu aparelho.',
                    es: 'Muestra las mezclas de Emoji Kitchen cuando escribes uno o dos emojis. Las imágenes vienen de Google, que ve qué emojis mezclas. Quien las recibe no contacta a Google. Apagado: solo las mezclas de NullPeer, hechas en tu dispositivo.',
                  ),
                  value: preferences.googleEmojiMix(userId),
                  onChanged: (value) async {
                    await preferences.setGoogleEmojiMix(userId, value);
                    setLocal(() {});
                  },
                ),
                Divider(color: AppColors.border, height: 20),
                Text(
                  tx(en: 'Who can send you friend requests', pt: 'Quem pode te enviar pedidos de amizade', es: 'Quién puede enviarte solicitudes'),
                  style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const SizedBox(height: 8),
                if (_mode != null)
                  SegmentedButton<String>(
                    key: const ValueKey('settings_request_mode'),
                    segments: [
                      ButtonSegment(
                        value: 'open',
                        label: Text(tx(en: 'Anyone', pt: 'Qualquer um', es: 'Cualquiera')),
                      ),
                      ButtonSegment(
                        value: 'approval',
                        label: Text(tx(en: 'With approval', pt: 'Com aprovação', es: 'Con aprobación')),
                      ),
                      ButtonSegment(
                        value: 'nobody',
                        label: Text(tx(en: 'Nobody', pt: 'Ninguém', es: 'Nadie')),
                      ),
                    ],
                    selected: {_mode!},
                    onSelectionChanged: (selection) => _apply(() => _friends.setRequestMode(selection.first)),
                  ),
                if (_loginByHandle != null) ...[
                  Divider(color: AppColors.border, height: 20),
                  _SwitchTile(
                    key: const ValueKey('settings_login_by_handle'),
                    title: tx(en: 'Sign in with public handle', pt: 'Entrar com o handle público', es: 'Iniciar sesión con el handle público'),
                    subtitle: tx(
                      en: 'Off: only your secret login ID works to sign in, which makes guessing attacks harder.',
                      pt: 'Desligado: só o seu ID de login secreto serve para entrar, o que dificulta tentativas de adivinhação.',
                      es: 'Apagado: solo tu ID de inicio secreto sirve para entrar, lo que dificulta los ataques por adivinación.',
                    ),
                    value: _loginByHandle!,
                    onChanged: (value) => _apply(() => ref.read(authServiceProvider).setLoginByHandle(value)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          _SectionHeader(tx(en: 'BLOCKED', pt: 'BLOQUEADOS', es: 'BLOQUEADOS')),
          _Card(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: _blocked.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      tx(en: 'You have not blocked anyone.', pt: 'Você não bloqueou ninguém.', es: 'No has bloqueado a nadie.'),
                      style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                    ),
                  )
                : Column(
                    children: [
                      for (final user in _blocked)
                        ListTile(
                          key: ValueKey('blocked_${user.id}'),
                          contentPadding: EdgeInsets.zero,
                          leading: AppAvatar(name: user.handle),
                          title: Text(user.uniqueName.isEmpty ? user.handle : '@${user.uniqueName}', style: TextStyle(color: AppColors.textPrimary)),
                          trailing: TextButton(
                            onPressed: () => _apply(() async {
                              await _friends.unblock(user.id);
                              await ref.read(friendsProvider.notifier).load();
                            }),
                            child: Text(tx(en: 'Unblock', pt: 'Desbloquear', es: 'Desbloquear')),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _AudioTab extends StatelessWidget {
  const _AudioTab();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _SectionHeader(tx(en: 'VOICE & VIDEO', pt: 'VOZ E VÍDEO', es: 'VOZ Y VÍDEO')),
      const _Card(child: AudioVideoSection()),
    ],
  );
}

class _NotificationsTab extends ConsumerStatefulWidget {
  const _NotificationsTab();

  @override
  ConsumerState<_NotificationsTab> createState() => _NotificationsTabState();
}

class _NotificationsTabState extends ConsumerState<_NotificationsTab> {
  Future<void> _setNotifications(String userId, bool value) async {
    final preferences = ref.read(appPreferencesProvider);
    if (value && !await ref.read(notifierProvider).requestPermission()) {
      if (mounted) {
        _notify(
          context,
          tx(
            en: 'Notifications are blocked. Allow them in the system or browser settings.',
            pt: 'As notificações estão bloqueadas. Permita nas configurações do sistema ou do navegador.',
            es: 'Las notificaciones están bloqueadas. Permítelas en los ajustes del sistema o del navegador.',
          ),
        );
      }
      return;
    }
    await preferences.setNotifications(userId, value);
    if (mounted) setState(() {});
  }

  String _detailLabel(NotificationDetail detail) => switch (detail) {
    NotificationDetail.full => tx(en: 'Full', pt: 'Completa', es: 'Completa'),
    NotificationDetail.sender => tx(en: 'Sender only', pt: 'Só quem mandou', es: 'Solo quién envió'),
    NotificationDetail.hidden => tx(en: 'Hidden', pt: 'Oculta', es: 'Oculta'),
  };

  String _detailExplanation(NotificationDetail detail) => switch (detail) {
    NotificationDetail.full => tx(
      en: 'Shows who sent it and the message text.',
      pt: 'Mostra quem mandou e o texto da mensagem.',
      es: 'Muestra quién envió y el texto del mensaje.',
    ),
    NotificationDetail.sender => tx(
      en: 'Shows the sender name but not the text: it says "New private message".',
      pt: 'Mostra o nome de quem mandou, mas não o texto: aparece "Nova mensagem privada".',
      es: 'Muestra el nombre de quien envió, pero no el texto: aparece "Nuevo mensaje privado".',
    ),
    NotificationDetail.hidden => tx(
      en: 'Shows neither who sent it nor the text: only "You received messages", in a single notification for all chats.',
      pt: 'Não mostra nem quem mandou, nem o texto: só "Você recebeu mensagens", numa notificação única para todas as conversas.',
      es: 'No muestra ni quién envió ni el texto: solo "Recibiste mensajes", en una única notificación para todas las conversaciones.',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final preferences = ref.watch(appPreferencesProvider);
    final detail = preferences.notificationDetail(userId);
    Future<void> save(Future<void> Function() change) async {
      await change();
      if (mounted) setState(() {});
    }

    final divider = Divider(color: AppColors.border, height: 16);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (SystemCallAlert.supported) ...[
          _SectionHeader(tx(en: 'CALLS', pt: 'LIGAÇÕES', es: 'LLAMADAS')),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: OutlinedButton.icon(
              key: const ValueKey('settings_enable_calls'),
              onPressed: () => openEnableCalls(context),
              icon: const Icon(Icons.phone_in_talk_rounded),
              label: Text(
                tx(en: 'Enable calls with the phone locked', pt: 'Ativar ligações com o celular bloqueado', es: 'Activar llamadas con el celular bloqueado'),
              ),
            ),
          ),
        ],
        _SectionHeader(tx(en: 'APP ALERTS AND SOUNDS', pt: 'ALERTAS E SONS DO APLICATIVO', es: 'ALERTAS Y SONIDOS DE LA APP')),
        _Card(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SwitchTile(
                key: const ValueKey('settings_notifications'),
                title: tx(
                  en: 'System notifications (desktop and phone)',
                  pt: 'Notificações no Sistema (Desktop e Celular)',
                  es: 'Notificaciones del sistema (escritorio y celular)',
                ),
                subtitle: tx(
                  en: 'Native system alerts when a message arrives.',
                  pt: 'Recebe alertas nativos do sistema operacional quando chegar uma mensagem.',
                  es: 'Alertas nativas del sistema cuando llega un mensaje.',
                ),
                value: preferences.notifications(userId),
                onChanged: (value) => _setNotifications(userId, value),
              ),
              divider,
              _SwitchTile(
                key: const ValueKey('settings_message_sound'),
                title: tx(en: 'Sound when receiving a message', pt: 'Som ao Receber Mensagem', es: 'Sonido al recibir un mensaje'),
                subtitle: tx(
                  en: 'Plays a soft sound when you receive a message.',
                  pt: 'Toca um aviso sonoro suave quando você receber uma mensagem.',
                  es: 'Reproduce un sonido suave al recibir un mensaje.',
                ),
                value: preferences.messageSound(userId),
                onChanged: (value) => save(() => preferences.setMessageSound(userId, value)),
              ),
              divider,
              _SwitchTile(
                key: const ValueKey('settings_call_ringtone'),
                title: tx(en: 'Ring for calls', pt: 'Tocar Campainha em Chamadas', es: 'Sonar en las llamadas'),
                subtitle: tx(
                  en: 'Plays the call sound when someone calls you.',
                  pt: 'Toca o som de chamada quando alguém te ligar.',
                  es: 'Reproduce el sonido de llamada cuando alguien te llama.',
                ),
                value: preferences.callRingtone(userId),
                onChanged: (value) => save(() => preferences.setCallRingtone(userId, value)),
              ),
              divider,
              Text(
                tx(en: 'What the notification shows', pt: 'O que a notificação mostra', es: 'Qué muestra la notificación'),
                style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final option in NotificationDetail.values)
                    ChoiceChip(
                      key: ValueKey('notification_detail_${option.name}'),
                      label: Text(_detailLabel(option)),
                      selected: detail == option,
                      onSelected: (_) => save(() => preferences.setNotificationDetail(userId, option)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(_detailExplanation(detail), style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
              divider,
              _SwitchTile(
                key: const ValueKey('settings_quiet_when_busy'),
                title: tx(en: 'Mute if you\'re "Busy"', pt: 'Silenciar se você estiver "Ocupado"', es: 'Silenciar si estás "Ocupado"'),
                subtitle: tx(
                  en: 'No sounds or alerts while your status is Busy.',
                  pt: 'Não toca barulho se o seu status estiver como Ocupado.',
                  es: 'Sin sonidos ni alertas mientras tu estado sea Ocupado.',
                ),
                value: preferences.quietWhenBusy(userId),
                onChanged: (value) => save(() => preferences.setQuietWhenBusy(userId, value)),
              ),
              if (BackgroundConnection.supported) ...[divider, const BackgroundSection()],
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionHeader(tx(en: 'MUTED FRIENDS', pt: 'AMIGOS SILENCIADOS', es: 'AMIGOS SILENCIADOS')),
        const _Card(padding: EdgeInsets.all(14), child: MutedFriendsSection()),
      ],
    );
  }
}

class _ChatsTab extends ConsumerStatefulWidget {
  const _ChatsTab();

  @override
  ConsumerState<_ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends ConsumerState<_ChatsTab> {
  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final preferences = ref.watch(appPreferencesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(tx(en: 'MESSAGES', pt: 'MENSAGENS', es: 'MENSAJES')),
        _Card(
          padding: const EdgeInsets.all(14),
          child: _SwitchTile(
            key: const ValueKey('settings_send_with_enter'),
            title: tx(en: 'Send with Enter', pt: 'Enviar com Enter', es: 'Enviar con Enter'),
            subtitle: tx(
              en: 'Enter sends the message and Shift+Enter breaks the line. Off: Enter breaks the line.',
              pt: 'Enter envia a mensagem e Shift+Enter quebra a linha. Desligado: Enter quebra a linha.',
              es: 'Enter envía el mensaje y Shift+Enter salta de línea. Apagado: Enter salta de línea.',
            ),
            value: preferences.sendWithEnter(userId),
            onChanged: (value) async {
              await preferences.setSendWithEnter(userId, value);
              setState(() {});
            },
          ),
        ),
        const SizedBox(height: 16),
        _SectionHeader(tx(en: 'STORAGE AND MEDIA', pt: 'ARMAZENAMENTO E MÍDIAS', es: 'ALMACENAMIENTO Y ARCHIVOS')),
        const _Card(padding: EdgeInsets.all(14), child: StorageSection()),
        const SizedBox(height: 16),
        _SectionHeader(tx(en: 'VOICE MESSAGE TRANSCRIPTION', pt: 'TRANSCRIÇÃO DE MENSAGENS DE VOZ', es: 'TRANSCRIPCIÓN DE MENSAJES DE VOZ')),
        const _Card(padding: EdgeInsets.all(14), child: TranscriptionSection()),
        const SizedBox(height: 16),
        _SectionHeader(tx(en: 'HISTORY', pt: 'HISTÓRICO', es: 'HISTORIAL')),
        const _Card(padding: EdgeInsets.all(14), child: HistorySection()),
        const SizedBox(height: 12),
        _Card(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: _ActionTile(
            key: const ValueKey('settings_clear_history'),
            icon: Icons.delete_sweep_outlined,
            color: AppColors.neonRed,
            title: tx(en: 'Clear all chats', pt: 'Limpar todas as conversas', es: 'Vaciar todos los chats'),
            subtitle: tx(
              en: 'Deletes the message history stored on this device. Your friends keep their copies.',
              pt: 'Apaga o histórico de mensagens guardado neste aparelho. Seus amigos mantêm as cópias deles.',
              es: 'Borra el historial de mensajes guardado en este dispositivo. Tus amigos conservan sus copias.',
            ),
            onTap: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  backgroundColor: AppColors.surfaceElevated,
                  title: Text(tx(en: 'Clear all chats?', pt: 'Limpar todas as conversas?', es: '¿Vaciar todos los chats?')),
                  content: Text(tx(en: 'This cannot be undone.', pt: 'Isso não pode ser desfeito.', es: 'Esto no se puede deshacer.')),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
                    ),
                    ElevatedButton(
                      key: const ValueKey('settings_clear_history_confirm'),
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.neonRed, foregroundColor: AppColors.textPrimary),
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: Text(tx(en: 'Clear', pt: 'Limpar', es: 'Vaciar')),
                    ),
                  ],
                ),
              );
              if (confirmed != true) return;
              final chat = ref.read(chatControllerProvider);
              ref.read(chatControllerProvider.notifier).deleteConversations(chat.conversations.keys.toList());
            },
          ),
        ),
        const SizedBox(height: 12),
        _Card(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: _ActionTile(
            key: const ValueKey('settings_import_whatsapp'),
            icon: Icons.import_export_outlined,
            color: AppColors.neonCyan,
            title: tx(en: 'Import WhatsApp chat', pt: 'Importar conversa do WhatsApp', es: 'Importar chat de WhatsApp'),
            subtitle: tx(
              en: 'Import a WhatsApp export (.txt or .zip) into the open conversation.',
              pt: 'Importa uma exportação do WhatsApp (.txt ou .zip) na conversa aberta.',
              es: 'Importa una exportación de WhatsApp (.txt o .zip) en la conversación abierta.',
            ),
            onTap: () => showImportWhatsAppDialog(context, ref),
          ),
        ),
      ],
    );
  }
}

class _SecurityTab extends ConsumerStatefulWidget {
  const _SecurityTab();

  @override
  ConsumerState<_SecurityTab> createState() => _SecurityTabState();
}

class _SecurityTabState extends ConsumerState<_SecurityTab> {
  bool? _twoFactor;
  List<SessionInfo> _sessions = const [];

  AccountService get _account => ref.read(accountServiceProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final enabled = await _account.twoFactorEnabled();
      final sessions = await _account.sessions();
      if (mounted) {
        setState(() {
          _twoFactor = enabled;
          _sessions = sessions;
        });
      }
    } on ApiException catch (error) {
      if (mounted) _notify(context, txError(error.errorCode));
    }
  }

  @override
  Widget build(BuildContext context) {
    final format = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(tx(en: 'APP LOCK', pt: 'BLOQUEIO DO APP', es: 'BLOQUEO DE LA APP')),
        const AppLockCard(),
        const SizedBox(height: 16),
        if (ref.watch(permissionManagerProvider).applicable) ...[
          _SectionHeader(tx(en: 'APP PERMISSIONS', pt: 'PERMISSÕES DO APP', es: 'PERMISOS DE LA APP')),
          const PermissionsCard(),
          const SizedBox(height: 16),
        ],
        _SectionHeader(tx(en: 'APP HEALTH', pt: 'SAÚDE DO APP', es: 'SALUD DE LA APP')),
        const AppHealthCard(),
        const SizedBox(height: 16),
        _SectionHeader(tx(en: 'ACCOUNT PROTECTION', pt: 'PROTEÇÃO DA CONTA', es: 'PROTECCIÓN DE LA CUENTA')),
        _Card(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              _ActionTile(
                key: const ValueKey('settings_change_password'),
                icon: Icons.lock_outline,
                title: tx(en: 'Change password', pt: 'Alterar senha', es: 'Cambiar contraseña'),
                subtitle: tx(en: 'Other sessions will be signed out', pt: 'As outras sessões serão encerradas', es: 'Las otras sesiones se cerrarán'),
                onTap: () async {
                  final changed = await showDialog<bool>(context: context, builder: (_) => const ChangePasswordDialog());
                  if (changed == true && context.mounted) _notify(context, tx(en: 'Password updated', pt: 'Senha atualizada', es: 'Contraseña actualizada'));
                },
              ),
              Divider(color: AppColors.border, height: 1),
              _ActionTile(
                key: const ValueKey('settings_two_factor'),
                icon: Icons.verified_user_outlined,
                title: tx(en: 'Two-step verification', pt: 'Verificação em duas etapas', es: 'Verificación en dos pasos'),
                subtitle: _twoFactor == null
                    ? '…'
                    : _twoFactor!
                    ? tx(
                        en: 'On: a code from your authenticator app is required to sign in',
                        pt: 'Ativada: um código do app autenticador é exigido para entrar',
                        es: 'Activada: se exige un código de la app autenticadora',
                      )
                    : tx(
                        en: 'Off: protect your account with an authenticator app',
                        pt: 'Desativada: proteja sua conta com um app autenticador',
                        es: 'Desactivada: protege tu cuenta con una app autenticadora',
                      ),
                trailing: Icon(
                  _twoFactor == true ? Icons.check_circle : Icons.chevron_right,
                  color: _twoFactor == true ? AppColors.neonGreen : AppColors.neonCyan,
                ),
                onTap: _twoFactor == null
                    ? null
                    : () async {
                        await showDialog<bool>(
                          context: context,
                          builder: (_) => TwoFactorDialog(enabled: _twoFactor!),
                        );
                        await _load();
                      },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionHeader(tx(en: 'ACTIVE SESSIONS', pt: 'SESSÕES ATIVAS', es: 'SESIONES ACTIVAS')),
        _Card(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              for (final session in _sessions)
                ListTile(
                  key: ValueKey('session_${session.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.key, color: session.current ? AppColors.neonGreen : AppColors.textMuted),
                  title: Text(
                    session.current ? tx(en: 'Current session', pt: 'Sessão atual', es: 'Sesión actual') : tx(en: 'Session', pt: 'Sessão', es: 'Sesión'),
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
                  ),
                  subtitle: Text(format.formatMediumDate(session.lastUsedAt), style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                  trailing: session.current
                      ? null
                      : IconButton(
                          tooltip: tx(en: 'End session', pt: 'Encerrar sessão', es: 'Cerrar sesión'),
                          icon: const Icon(Icons.close, color: AppColors.neonRed),
                          onPressed: () async {
                            try {
                              await _account.revokeSession(session.id);
                            } on ApiException catch (error) {
                              if (context.mounted) _notify(context, txError(error.errorCode));
                            }
                            await _load();
                          },
                        ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionHeader(tx(en: 'ENCRYPTION', pt: 'CRIPTOGRAFIA', es: 'CIFRADO')),
        _Card(
          child: Column(
            children: [
              _InfoRow(
                tx(en: 'Messages', pt: 'Mensagens', es: 'Mensajes'),
                tx(en: 'End-to-end (X25519 + AES-256-GCM)', pt: 'Ponta a ponta (X25519 + AES-256-GCM)', es: 'De extremo a extremo (X25519 + AES-256-GCM)'),
              ),
              const SizedBox(height: 8),
              _InfoRow(
                tx(en: 'Local history', pt: 'Histórico local', es: 'Historial local'),
                tx(en: 'Encrypted on this device', pt: 'Salvo no aparelho com criptografia', es: 'Cifrado en este dispositivo'),
              ),
              const SizedBox(height: 8),
              _InfoRow(
                tx(en: 'Profile and notes', pt: 'Perfil e notas', es: 'Perfil y notas'),
                tx(en: 'Encrypted before upload', pt: 'Cifrados antes do envio', es: 'Cifrados antes de subir'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Flexible(
        child: Text(label, style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: TextStyle(color: AppColors.textPrimary, fontSize: 12, fontWeight: FontWeight.w500),
        ),
      ),
    ],
  );
}

class _AppearanceTab extends ConsumerWidget {
  const _AppearanceTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    final notifier = ref.read(appearanceProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(tx(en: 'MESSAGE SPACING', pt: 'ESPAÇAMENTO DE MENSAGENS', es: 'ESPACIADO DE MENSAJES')),
        _Card(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final spacing in MessageSpacing.values)
                ChoiceChip(
                  key: ValueKey('settings_spacing_${spacing.name}'),
                  label: Text(spacing.label),
                  selected: appearance.spacing == spacing,
                  onSelected: (_) => notifier.setSpacing(spacing),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SectionHeader(tx(en: 'ACCESSIBILITY', pt: 'ACESSIBILIDADE', es: 'ACCESIBILIDAD')),
        const _Card(child: AccessibilityPanel()),
        const SizedBox(height: 14),
        _SectionHeader(tx(en: 'LANGUAGE', pt: 'IDIOMA', es: 'IDIOMA')),
        const _Card(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: DropdownButtonHideUnderline(child: LanguageSelector()),
        ),
      ],
    );
  }
}

class _VersionTab extends StatelessWidget {
  const _VersionTab();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _SectionHeader(tx(en: 'SYSTEM UPDATES', pt: 'ATUALIZAÇÕES DO SISTEMA', es: 'ACTUALIZACIONES DEL SISTEMA')),
      const _Card(child: _UpdatePanel()),
      const SizedBox(height: 16),
      _SectionHeader(tx(en: 'CONNECTION', pt: 'CONEXÃO', es: 'CONEXIÓN')),
      const _Card(padding: EdgeInsets.all(14), child: ConnectionSection()),
    ],
  );
}

class _UpdatePanel extends ConsumerWidget {
  const _UpdatePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);
    final offer = state.offer;
    final megabytes = ((offer?.release.size ?? 0) / (1 << 20)).ceil();
    final status = switch (state.phase) {
      UpdatePhase.idle || UpdatePhase.checking => tx(en: 'Checking for updates…', pt: 'Procurando atualizações…', es: 'Buscando actualizaciones…'),
      UpdatePhase.upToDate => tx(en: 'You are up to date', pt: 'Você está na versão mais recente', es: 'Estás al día'),
      UpdatePhase.available when state.waitingForWifi => tx(
        en: 'Version ${offer?.release.label} is available. It downloads on Wi-Fi ($megabytes MB), or tap Update to use mobile data.',
        pt: 'A versão ${offer?.release.label} está disponível. Ela baixa no Wi-Fi ($megabytes MB), ou toque em Atualizar para usar os dados móveis.',
        es: 'La versión ${offer?.release.label} está disponible. Se descarga con Wi-Fi ($megabytes MB), o toca Actualizar para usar datos móviles.',
      ),
      UpdatePhase.available => tx(
        en: 'Version ${offer?.release.label} is available',
        pt: 'A versão ${offer?.release.label} está disponível',
        es: 'La versión ${offer?.release.label} está disponible',
      ),
      UpdatePhase.ready when state.mode == InstallMode.whenIdle => tx(
        en: 'Version ${offer?.release.label} is downloaded and installs when you leave the app',
        pt: 'A versão ${offer?.release.label} foi baixada e será instalada quando você sair do app',
        es: 'La versión ${offer?.release.label} se descargó y se instalará cuando salgas de la app',
      ),
      UpdatePhase.downloading => tx(
        en: 'Downloading ${(state.progress * 100).round()}%',
        pt: 'Baixando ${(state.progress * 100).round()}%',
        es: 'Descargando ${(state.progress * 100).round()}%',
      ),
      UpdatePhase.ready => tx(
        en: 'Version ${offer?.release.label} is downloaded and ready to install',
        pt: 'A versão ${offer?.release.label} foi baixada e está pronta para instalar',
        es: 'La versión ${offer?.release.label} se descargó y está lista para instalar',
      ),
      UpdatePhase.installed => tx(en: 'Restart to finish updating', pt: 'Reinicie para concluir a atualização', es: 'Reinicia para terminar la actualización'),
      UpdatePhase.failed => txError(state.error ?? 'ERR_UNKNOWN'),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.system_update_alt, color: AppColors.neonCyan, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tx(en: 'Continuous update system', pt: 'Sistema de Atualização Contínua', es: 'Sistema de actualización continua'),
                style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          tx(
            en: 'Updates are signed with Ed25519 and checked with SHA-256. Small fixes arrive as patches, without reinstalling the app.',
            pt: 'As atualizações são assinadas com Ed25519 e verificadas com SHA-256. Correções pequenas chegam como patches, sem reinstalar o app.',
            es: 'Las actualizaciones se firman con Ed25519 y se verifican con SHA-256. Las correcciones pequeñas llegan como parches, sin reinstalar la app.',
          ),
          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        _InfoRow(
          tx(en: 'Installed version', pt: 'Versão instalada', es: 'Versión instalada'),
          [state.installed?.label ?? '—', if (appConfig.buildTag.isNotEmpty) appConfig.buildTag].join(' · '),
        ),
        const SizedBox(height: 8),
        Text(
          status,
          key: const ValueKey('update_status'),
          style: TextStyle(color: state.phase == UpdatePhase.failed ? AppColors.neonRed : AppColors.textMuted, fontSize: 12),
        ),
        if (state.phase == UpdatePhase.downloading)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(value: state.progress),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('update_check'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.neonCyan,
                side: BorderSide(color: AppColors.neonCyan),
              ),
              onPressed: state.phase == UpdatePhase.checking || state.phase == UpdatePhase.downloading ? null : controller.check,
              icon: const Icon(Icons.refresh, size: 16),
              label: Text(tx(en: 'Check now', pt: 'Verificar agora', es: 'Buscar ahora')),
            ),
            if ((state.phase == UpdatePhase.available || state.phase == UpdatePhase.ready) && offer != null)
              FilledButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => UpdateDialog(offer: offer),
                ),
                icon: const Icon(Icons.download, size: 16),
                label: Text(tx(en: 'Update', pt: 'Atualizar', es: 'Actualizar')),
              ),
            if (state.phase == UpdatePhase.installed)
              FilledButton.icon(
                key: const ValueKey('update_restart'),
                onPressed: controller.restart,
                icon: const Icon(Icons.restart_alt, size: 16),
                label: Text(tx(en: 'Restart', pt: 'Reiniciar', es: 'Reiniciar')),
              ),
          ],
        ),
      ],
    );
  }
}
