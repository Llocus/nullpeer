import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../../core/ui/app_ui.dart';
import '../../../core/ui/header_actions.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/widgets/code_prompt.dart';
import '../../chat/models/presence.dart';
import '../../chat/providers/chat_providers.dart';
import '../../profile/edit_profile_dialog.dart';
import '../../profile/profile.dart';
import '../../profile/profile_providers.dart';

class OwnIdentity {
  const OwnIdentity({required this.name, required this.handle, required this.profile, required this.presence});

  final String name;
  final String handle;
  final Profile profile;
  final PresenceStatus presence;
}

final ownIdentityProvider = Provider<OwnIdentity>((ref) {
  final session = ref.watch(authControllerProvider.select((auth) => auth.session));
  final profile = ref.watch(ownProfileProvider);
  final presence = ref.watch(chatControllerProvider.select((chat) => chat.ownPresence));
  final handle = session == null ? '' : (session.uniqueName.isNotEmpty ? '@${session.uniqueName}' : session.handle);
  final name = profile.displayName.trim().isNotEmpty ? profile.displayName.trim() : (session?.handle ?? '');
  return OwnIdentity(name: name, handle: handle, profile: profile, presence: presence);
});

class OwnAvatar extends ConsumerWidget {
  const OwnAvatar({super.key, this.radius = 14, this.borderColor});

  final double radius;
  final Color? borderColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = ref.watch(ownIdentityProvider);
    return AppAvatar(
      photo: own.profile.photoBytes,
      name: own.name,
      radius: radius,
      presence: own.presence,
      statusBorderColor: borderColor ?? AppColors.serverBackground,
    );
  }
}

Future<void> confirmLogout(BuildContext context, WidgetRef ref) async {
  final auth = ref.read(authControllerProvider.notifier);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          const Icon(Icons.logout, color: AppColors.neonRed, size: 22),
          const SizedBox(width: 10),
          Text(
            tx(en: 'Log out', pt: 'Sair da conta', es: 'Cerrar sesión'),
            style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 18),
          ),
        ],
      ),
      content: Text(
        tx(
          en: 'Do you really want to log out of your NullPeer account?',
          pt: 'Deseja realmente desconectar da sua conta NullPeer?',
          es: '¿Seguro que quieres cerrar sesión en tu cuenta de NullPeer?',
        ),
        style: TextStyle(color: AppColors.textMuted, fontSize: 14),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(
            tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
            style: TextStyle(color: AppColors.textMuted),
          ),
        ),
        ElevatedButton(
          key: const ValueKey('logout_confirm'),
          onPressed: () => Navigator.pop(dialogContext, true),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.neonRed,
            foregroundColor: AppColors.textPrimary,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          child: Text(tx(en: 'Log out', pt: 'Desconectar', es: 'Cerrar sesión')),
        ),
      ],
    ),
  );
  if (confirmed == true) await auth.logout();
}

Future<void> showAccountSwitcher(BuildContext context) => showDialog<void>(context: context, builder: (_) => const _AccountSwitcher());

class _AccountSwitcher extends ConsumerStatefulWidget {
  const _AccountSwitcher();

  @override
  ConsumerState<_AccountSwitcher> createState() => _AccountSwitcherState();
}

class _AccountSwitcherState extends ConsumerState<_AccountSwitcher> {
  late List<SavedAccount> _accounts = ref.read(appPreferencesProvider).accounts();

  Future<void> _forget(SavedAccount account) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: AppColors.ink(0.12)),
        ),
        title: Text(
          tx(en: 'Remove saved profile', pt: 'Remover Perfil Salvo', es: 'Quitar perfil guardado'),
          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
        ),
        content: Text(
          tx(
            en: '${account.handle} will no longer appear in the list on this device. The account itself is not deleted.',
            pt: '${account.handle} deixará de aparecer na lista deste dispositivo. A conta em si não é apagada.',
            es: '${account.handle} dejará de aparecer en la lista de este dispositivo. La cuenta no se elimina.',
          ),
          style: TextStyle(color: AppColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.neonRed, foregroundColor: AppColors.textPrimary),
            child: Text(tx(en: 'Remove', pt: 'Remover', es: 'Quitar')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final preferences = ref.read(appPreferencesProvider);
    await preferences.forgetAccount(account.loginId);
    if (mounted) setState(() => _accounts = preferences.accounts());
  }

  Future<void> _switch(SavedAccount account) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _PasswordPrompt(account: account),
    );
    if (password == null || !mounted) return;
    final controller = ref.read(authControllerProvider.notifier);
    final switched = await withSecondFactor<bool>(
      context,
      ref,
      (code) async => await controller.switchAccount(account.loginId, password, totp: code) ? true : null,
    );
    if (switched == true) {
      navigator.pop();
      return;
    }
    final error = ref.read(authControllerProvider).error;
    if (error != null) messenger.showSnackBar(SnackBar(content: Text(txError(error)), backgroundColor: AppColors.neonRed));
  }

  Future<void> _addAccount() async {
    Navigator.pop(context);
    await ref.read(authControllerProvider.notifier).logout();
  }

  @override
  Widget build(BuildContext context) {
    final currentLogin = ref.watch(authControllerProvider.select((auth) => auth.session?.loginId));
    return AlertDialog(
      backgroundColor: const Color(0xFF161722),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: AppColors.ink(0.12)),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      actionsPadding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      title: Row(
        children: [
          Icon(Icons.switch_account_rounded, color: AppColors.neonCyan, size: 24),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tx(en: 'Switch profile', pt: 'Trocar de Perfil', es: 'Cambiar de perfil'),
              style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ),
          IconButton(
            tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
            icon: Icon(Icons.close, color: AppColors.ink(0.54), size: 20),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tx(
                  en: 'Select an account to switch, entering only the password:',
                  pt: 'Selecione uma conta para alternar inserindo apenas a senha:',
                  es: 'Selecciona una cuenta para cambiar, ingresando solo la contraseña:',
                ),
                style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              if (_accounts.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: AppColors.textPrimary.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    tx(
                      en: 'No other saved account on this device.',
                      pt: 'Nenhuma outra conta salva neste dispositivo.',
                      es: 'No hay otra cuenta guardada en este dispositivo.',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                  ),
                )
              else
                for (final account in _accounts) _accountRow(account, account.loginId == currentLogin),
            ],
          ),
        ),
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.neonCyan,
              side: BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.4)),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.person_add_rounded, size: 16),
            label: Text(
              tx(en: 'Log in with another account', pt: 'Entrar com Outra Conta', es: 'Entrar con otra cuenta'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            onPressed: _addAccount,
          ),
        ),
      ],
    );
  }

  Widget _accountRow(SavedAccount account, bool current) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: current ? AppColors.neonCyan.withValues(alpha: 0.08) : const Color(0xFF1E202C),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: current ? AppColors.neonCyan.withValues(alpha: 0.4) : AppColors.ink(0.1), width: current ? 1.2 : 0.8),
      ),
      child: Row(
        children: [
          AppAvatar(
            photo: Profile(photo: account.photo).photoBytes,
            name: account.label,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  account.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 14),
                ),
                Text(
                  account.handle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: current ? AppColors.neonCyan : AppColors.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          if (current)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.neonGreen.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.neonGreen.withValues(alpha: 0.4)),
              ),
              child: Text(
                tx(en: 'Active', pt: 'Ativo', es: 'Activo'),
                style: const TextStyle(color: AppColors.neonGreen, fontWeight: FontWeight.bold, fontSize: 11),
              ),
            )
          else ...[
            IconButton(
              tooltip: tx(en: 'Remove profile from this device', pt: 'Remover perfil deste dispositivo', es: 'Quitar perfil de este dispositivo'),
              icon: Icon(Icons.delete_outline, color: AppColors.ink(0.38), size: 18),
              onPressed: () => _forget(account),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.neonCyan,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => _switch(account),
              child: Text(
                tx(en: 'Switch', pt: 'Alternar', es: 'Cambiar'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PasswordPrompt extends StatefulWidget {
  const _PasswordPrompt({required this.account});

  final SavedAccount account;

  @override
  State<_PasswordPrompt> createState() => _PasswordPromptState();
}

class _PasswordPromptState extends State<_PasswordPrompt> {
  final _controller = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_controller.text.isNotEmpty) Navigator.pop(context, _controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        widget.account.label,
        style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
      ),
      content: SizedBox(
        width: 360,
        child: TextField(
          key: const ValueKey('switch_password'),
          controller: _controller,
          autofocus: true,
          obscureText: _obscure,
          onSubmitted: (_) => _submit(),
          style: TextStyle(color: AppColors.textPrimary),
          decoration: AppUi.field(
            label: tx(en: 'Password', pt: 'Senha', es: 'Contraseña'),
            icon: Icons.lock_outline,
            suffix: AppUi.passwordToggle(
              _obscure,
              () => setState(() => _obscure = !_obscure),
              tx(en: 'Show password', pt: 'Mostrar senha', es: 'Mostrar contraseña'),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        ElevatedButton(
          key: const ValueKey('switch_submit'),
          onPressed: _submit,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: Colors.black),
          child: Text(tx(en: 'Switch', pt: 'Alternar', es: 'Cambiar')),
        ),
      ],
    );
  }
}

Future<void> showMobileProfileSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: AppColors.surfaceElevated,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
  builder: (_) => const _MobileProfileSheet(),
);

class _MobileProfileSheet extends ConsumerWidget {
  const _MobileProfileSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = ref.watch(ownIdentityProvider);
    void editProfile() {
      Navigator.pop(context);
      showEditProfileDialog(context);
    }

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SheetHandle(),
              const SizedBox(height: 16),
              Row(
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(30),
                    onTap: editProfile,
                    child: AppAvatar(
                      photo: own.profile.photoBytes,
                      name: own.name,
                      radius: 30,
                      presence: own.presence,
                      statusBorderColor: AppColors.surfaceElevated,
                      badge: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(color: AppColors.cyanSecondary, shape: BoxShape.circle),
                        child: Icon(Icons.edit, size: 12, color: AppColors.textPrimary),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          own.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 17),
                        ),
                        Text(own.handle, style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
                        if (own.profile.note.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            own.profile.note,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontStyle: FontStyle.italic),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.cyanSecondary,
                    side: BorderSide(color: AppColors.cyanSecondary, width: 1.2),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  icon: const Icon(Icons.edit, size: 16),
                  label: Text(
                    tx(en: 'Edit profile (photo, name and status)', pt: 'Editar Perfil (Foto, Nome e Recado)', es: 'Editar perfil (foto, nombre y estado)'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  onPressed: editProfile,
                ),
              ),
              const SizedBox(height: 14),
              Divider(color: AppColors.border, height: 1),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final status in PresenceStatus.selectable)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: InkWell(
                          key: ValueKey('status_${status.name}'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            ref.read(chatControllerProvider.notifier).setPresence(status);
                            Navigator.pop(context);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                            decoration: BoxDecoration(
                              color: own.presence == status ? AppColors.ink(0.1) : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: own.presence == status ? status.color : Colors.transparent),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                StatusDot(status: status, borderColor: Colors.transparent),
                                const SizedBox(height: 4),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(status.label, maxLines: 1, style: TextStyle(color: AppColors.textPrimary, fontSize: 12)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(color: AppColors.border, height: 1),
              const SizedBox(height: 8),
              ListTile(
                leading: Icon(Icons.switch_account_rounded, color: AppColors.neonCyan),
                title: Text(
                  tx(en: 'Switch profile', pt: 'Trocar de Perfil', es: 'Cambiar de perfil'),
                  style: TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  tx(en: 'Switch to another saved account', pt: 'Alternar para outra conta salva', es: 'Cambiar a otra cuenta guardada'),
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                onTap: () {
                  Navigator.pop(context);
                  showAccountSwitcher(context);
                },
              ),
              ListTile(
                key: const ValueKey('logout'),
                leading: const Icon(Icons.logout, color: AppColors.neonRed),
                title: Text(
                  tx(en: 'Log out of account', pt: 'Desconectar da conta', es: 'Cerrar sesión de la cuenta'),
                  style: const TextStyle(color: AppColors.neonRed, fontWeight: FontWeight.bold),
                ),
                onTap: () {
                  Navigator.pop(context);
                  confirmLogout(context, ref);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showProfileMenu(BuildContext context) =>
    showDialog<void>(context: context, barrierColor: Colors.transparent, builder: (_) => const _ProfileMenu());

class _ProfileMenu extends ConsumerWidget {
  const _ProfileMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = ref.watch(ownIdentityProvider);
    final card = AppColors.surfaceElevated;
    return _Anchored(
      width: 330,
      radius: 12,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 120,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 70,
                    decoration: const BoxDecoration(
                      color: AppColors.profileBanner,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
                    ),
                  ),
                ),
                Positioned(
                  top: 25,
                  left: 16,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(color: card, shape: BoxShape.circle),
                    child: AppAvatar(photo: own.profile.photoBytes, name: own.name, radius: 40),
                  ),
                ),
                Positioned(
                  top: 85,
                  left: 75,
                  child: StatusDot(status: own.presence, size: 22, borderColor: card),
                ),
                if (own.profile.note.isNotEmpty)
                  Positioned(
                    top: 80,
                    left: 110,
                    right: 16,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(8)),
                      child: Row(
                        children: [
                          Icon(Icons.add_circle_outline, size: 16, color: AppColors.menuText.withValues(alpha: 0.7)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              own.profile.note,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: AppColors.menuText.withValues(alpha: 0.7), fontSize: 13, fontStyle: FontStyle.italic),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    own.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  Text(own.handle, style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Container(
              decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(8)),
              child: Column(
                children: [
                  MenuOption(
                    key: const ValueKey('profile_menu_edit'),
                    icon: Icons.edit,
                    text: tx(en: 'Edit profile', pt: 'Editar perfil', es: 'Editar perfil'),
                    onTap: () {
                      Navigator.pop(context);
                      showEditProfileDialog(context);
                    },
                  ),
                  _divider,
                  MenuOption(
                    key: const ValueKey('profile_menu_status'),
                    icon: Icons.circle,
                    iconColor: own.presence.color,
                    text: own.presence.label,
                    arrow: true,
                    onTap: () {
                      Navigator.pop(context);
                      showDialog<void>(context: context, barrierColor: Colors.transparent, builder: (_) => const _StatusMenu());
                    },
                  ),
                  _divider,
                  MenuOption(
                    icon: Icons.switch_account_rounded,
                    iconColor: AppColors.neonCyan,
                    text: tx(en: 'Switch profile', pt: 'Trocar de Perfil', es: 'Cambiar de perfil'),
                    onTap: () {
                      Navigator.pop(context);
                      showAccountSwitcher(context);
                    },
                  ),
                  MenuOption(
                    key: const ValueKey('logout'),
                    icon: Icons.exit_to_app,
                    iconColor: AppColors.neonRed,
                    text: tx(en: 'Log out', pt: 'Desconectar', es: 'Cerrar sesión'),
                    onTap: () {
                      Navigator.pop(context);
                      confirmLogout(context, ref);
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static final _divider = Divider(height: 1, color: AppColors.textPrimary.withValues(alpha: 0.05), indent: 12, endIndent: 12);
}

class _StatusMenu extends ConsumerWidget {
  const _StatusMenu();

  static const _order = [PresenceStatus.online, PresenceStatus.busy, PresenceStatus.away, PresenceStatus.invisible];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(chatControllerProvider.select((chat) => chat.ownPresence));
    return _Anchored(
      width: 250,
      radius: 8,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final status in _order)
            InkWell(
              key: ValueKey('status_${status.name}'),
              onTap: () {
                ref.read(chatControllerProvider.notifier).setPresence(status);
                Navigator.pop(context);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 14, color: status.color),
                    const SizedBox(width: 12),
                    Text(status.label, style: TextStyle(color: AppColors.textPrimary, fontSize: 14)),
                    const Spacer(),
                    if (current == status) Icon(Icons.check, size: 16, color: AppColors.textPrimary),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Anchored extends StatelessWidget {
  const _Anchored({required this.width, required this.radius, required this.child});

  final double width;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: GestureDetector(onTap: () => Navigator.pop(context))),
        Positioned(
          left: 16,
          bottom: 70,
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: width,
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(radius),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 15, offset: const Offset(0, 8))],
              ),
              child: child,
            ),
          ),
        ),
      ],
    );
  }
}

class MenuOption extends StatelessWidget {
  const MenuOption({super.key, required this.icon, required this.text, required this.onTap, this.iconColor, this.arrow = false});

  final IconData icon;
  final String text;
  final VoidCallback onTap;
  final Color? iconColor;
  final bool arrow;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      mouseCursor: SystemMouseCursors.click,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: iconColor ?? AppColors.menuIcon),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: AppColors.menuText, fontSize: 15, fontWeight: FontWeight.w500),
              ),
            ),
            if (arrow) Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.menuIcon),
          ],
        ),
      ),
    );
  }
}
