import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/translations.dart';
import '../../core/preferences/preferences_provider.dart';
import '../../core/theme.dart';
import '../../core/ui/resizable_panel.dart';
import '../../widgets/app_logo.dart';

import 'dart:async';

import '../calls/widgets/enable_calls_screen.dart';
import '../calls/widgets/microphone_access.dart';
import '../chat/services/share_in.dart';
import '../chat/services/share_received.dart';
import '../chat/widgets/share_picker.dart';
import '../calls/models/call.dart';
import '../calls/providers/call_providers.dart';
import '../calls/services/call_service.dart';
import '../calls/widgets/active_call.dart';
import '../calls/widgets/call_history.dart';
import '../calls/widgets/incoming_call.dart';
import '../chat/providers/chat_providers.dart';
import '../chat/providers/friends_providers.dart';
import '../chat/widgets/chat_area.dart';
import '../servers/providers/servers_providers.dart';
import '../servers/screens/servers_screen.dart';
import '../settings/screens/settings_screen.dart';
import 'home_navigation.dart';
import 'home_section.dart';
import 'widgets/account_menus.dart';
import 'widgets/dms_sidebar.dart';
import 'widgets/friends_dashboard.dart';
import 'widgets/mobile_menu.dart';
import 'widgets/server_rail.dart';
import '../activities/widgets/apps_dashboard.dart';
import '../auth/providers/auth_providers.dart';
import '../servers/models/server.dart';
import '../library/widgets/downloads_view.dart';
import '../library/providers/library_providers.dart';
import '../chat/services/media_service.dart';
import '../calls/providers/group_call_providers.dart';
import '../calls/widgets/group_call.dart';
import '../groups/models/group_state.dart';
import '../library/widgets/library_view.dart';
import 'widgets/start_chat_sheet.dart';
import '../../core/accessibility/accessibility_service.dart';
import '../assistant/services/action_catalog.dart';
import '../assistant/services/device_capabilities.dart';
import '../assistant/widgets/assistant_bottom_sheet.dart';
import '../transcription/services/model_store.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  static const desktopBreakpoint = 850.0;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _scaffold = GlobalKey<ScaffoldState>();
  HomeSection _section = HomeSection.conversations;
  String? _chatId;
  String? _serverId;
  StreamSubscription<CallEnded>? _callEnded;
  HomeSection _menuOption = HomeSection.library;

  @override
  void initState() {
    super.initState();
    _callEnded = ref.read(callControllerProvider.notifier).ended.listen((ended) {
      final message = endedMessage(ended.reason, outgoing: ended.call.outgoing);
      if (message.isNotEmpty && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    });
    PendingShare.instance.waiting.addListener(_shareArrived);
    unawaited(ShareIn.instance.start());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _shareArrived();
      if (mounted) unawaited(askForCallPermissionsIfNeeded(context, ref));
      final pending = ref.read(chatNavigationProvider);
      if (!mounted || pending == null) return;
      _openChat(pending);
      ref.read(chatNavigationProvider.notifier).consumed();
    });
  }

  @override
  void dispose() {
    PendingShare.instance.waiting.removeListener(_shareArrived);
    _callEnded?.cancel();
    super.dispose();
  }

  bool _choosingShare = false;

  Future<void> _shareArrived() async {
    if (_choosingShare || !mounted || PendingShare.instance.waiting.value.isEmpty) return;
    _choosingShare = true;
    String? picked;
    await showDialog<void>(
      context: context,
      builder: (dialog) => SharePicker(
        onPick: (chatId) {
          picked = chatId;
          Navigator.of(dialog).pop();
        },
      ),
    );
    _choosingShare = false;
    final chatId = picked;
    if (chatId == null) {
      PendingShare.instance.discard();
    } else if (mounted) {
      _openChat(chatId);
    }
  }

  Future<void> _callBack(String peerId, CallKind kind) async {
    _openChat(peerId);
    if (ref.read(callControllerProvider) != null || ref.read(groupCallControllerProvider) != null) return;
    if (GroupState.isGroupId(peerId)) {
      final groups = ref.read(groupCallControllerProvider.notifier);
      final started = await startWithMicrophone(
        context,
        ref,
        () => ref.read(groupRoomsProvider).containsKey(peerId) ? groups.join(groupId: peerId) : groups.start(peerId, kind),
        microphoneFailed: () => groups.lastMediaError != null,
      );
      if (!started && groups.lastMediaError == null && mounted) _callFailed();
      return;
    }
    final controller = ref.read(callControllerProvider.notifier);
    final started = await startWithMicrophone(context, ref, () => controller.start(peerId, kind), microphoneFailed: () => controller.lastMediaError != null);
    if (!started && controller.lastMediaError == null && mounted) _callFailed();
  }

  void _callFailed() => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(endedMessage(CallEndReason.unavailable))));

  Widget? _callBar() {
    final group = ref.watch(groupCallControllerProvider);
    if (group != null && group.joined && !(_section == HomeSection.conversations && _chatId == group.groupId)) {
      return SizedBox(height: 64, child: GroupCallView(compact: true, onOpen: () => _openChat(group.groupId)));
    }
    final call = ref.watch(callControllerProvider);
    if (call == null || call.ringing || (_section == HomeSection.conversations && _chatId == call.peerId)) return null;
    return SizedBox(height: 64, child: ActiveCallView(compact: true, onToggleChat: () => _openChat(call.peerId)));
  }

  Future<void> _clearCalls() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        title: Text(tx(en: 'Clear call history?', pt: 'Limpar histórico de chamadas?', es: '¿Borrar el historial de llamadas?')),
        content: Text(tx(en: 'This cannot be undone.', pt: 'Isso não pode ser desfeito.', es: 'Esto no se puede deshacer.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          FilledButton(
            key: const ValueKey('calls_clear_confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.neonRed, foregroundColor: AppColors.textPrimary),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tx(en: 'Clear', pt: 'Limpar', es: 'Borrar')),
          ),
        ],
      ),
    );
    if (confirmed == true) ref.read(chatControllerProvider.notifier).clearCalls();
  }

  void _openChat(String id) => setState(() {
    _section = HomeSection.conversations;
    _serverId = null;
    _chatId = id;
  });

  void _closeChat() => setState(() => _chatId = null);

  void _go(HomeSection section) => setState(() {
    _section = section;
    if (section != HomeSection.conversations) _chatId = null;
  });

  void _openServers({required bool desktop}) {
    final servers = ref.read(serversControllerProvider).servers;
    if (servers.isNotEmpty) {
      _openServer(servers.first.id, desktop: desktop);
      return;
    }
    if (!desktop) _scaffold.currentState?.openDrawer();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tx(
            en: 'Create or join a server with the + in the server bar.',
            pt: 'Crie ou entre num servidor pelo + da barra de servidores.',
            es: 'Crea o entra en un servidor con el + de la barra de servidores.',
          ),
        ),
      ),
    );
  }

  void _openServer(String? id, {required bool desktop}) {
    if (!desktop) _scaffold.currentState?.closeDrawer();
    setState(() {
      _serverId = id;
      if (!desktop) _section = id == null ? HomeSection.conversations : HomeSection.servers;
    });
  }

  Future<void> _openAssistant() async {
    final capabilities = await DeviceCapabilities.measure();
    final evaluations = evaluateAll(capabilities);
    final gates = _HomeAppGates(this);
    if (!mounted) return;
    await AssistantBottomSheet.show(
      context,
      app: gates,
      capabilities: capabilities,
      evaluations: evaluations,
      transcription: const {'base': (name: 'Fast', sizeMb: 142), 'small': (name: 'Accurate', sizeMb: 466)},
    );
  }

  bool get _canPop => _section == HomeSection.conversations && _chatId == null;

  void _back() => setState(() {
    if (_chatId != null) {
      _chatId = null;
    } else if (_section == HomeSection.settings || _section == HomeSection.library || _section == HomeSection.downloads) {
      _section = HomeSection.menu;
    } else {
      _section = HomeSection.conversations;
      _serverId = null;
    }
  });

  Widget _rail({required bool desktop}) {
    final rawServers = ref.watch(serversControllerProvider.select((state) => state.servers));
    final prefs = ref.watch(appPreferencesProvider);
    final userId = ref.watch(authControllerProvider).session?.userId ?? '';
    final order = prefs.serverOrder(userId);
    final servers = order.isEmpty
        ? rawServers
        : (List<Server>.from(rawServers)..sort((a, b) {
            final ia = order.indexOf(a.id);
            final ib = order.indexOf(b.id);
            if (ia == -1 && ib == -1) return 0;
            if (ia == -1) return 1;
            if (ib == -1) return -1;
            return ia.compareTo(ib);
          }));
    return ServerRail(
      servers: servers,
      unreadServers: ref.watch(serverUnreadProvider),
      unreadDirect: ref.watch(chatControllerProvider.select((chat) => chat.totalUnread)),
      selectedId: desktop || _section == HomeSection.servers ? _serverId : null,
      width: desktop ? 72 : 80,
      onDirectMessages: () => _openServer(null, desktop: desktop),
      onServer: (id) => _openServer(id, desktop: desktop),
      onAssistant: _openAssistant,
      onReorder: (newOrder) async {
        if (userId.isNotEmpty) {
          await prefs.setServerOrder(userId, newOrder);
          if (mounted) setState(() {});
        }
      },
      onAddServer: () async {
        if (!desktop) _scaffold.currentState?.closeDrawer();
        final serverId = await showAddServerDialog(context, ref);
        if (serverId != null && mounted) _openServer(serverId, desktop: desktop);
      },
    );
  }

  Widget _menuPanel() {
    final downloads = ref.watch(downloadsProvider);
    final downloadingCount = downloads.where((entry) => entry.state == DownloadState.downloading).length;
    return Container(
      width: 240,
      color: AppColors.serverBackground,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Text(
              tx(en: 'MENU', pt: 'MENU', es: 'MENÚ'),
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.6),
            ),
          ),
          _menuItem(Icons.apps_rounded, tx(en: 'Apps', pt: 'Apps', es: 'Apps'), HomeSection.apps, () => setState(() => _menuOption = HomeSection.apps)),
          _menuItem(
            Icons.download_rounded,
            tx(en: 'Downloads', pt: 'Downloads', es: 'Descargas'),
            HomeSection.downloads,
            () => setState(() => _menuOption = HomeSection.downloads),
            badge: downloadingCount,
          ),
          _menuItem(
            Icons.perm_media_rounded,
            tx(en: 'Media', pt: 'Mídias', es: 'Medios'),
            HomeSection.library,
            () => setState(() => _menuOption = HomeSection.library),
          ),
        ],
      ),
    );
  }

  Widget _menuItem(IconData icon, String label, HomeSection section, VoidCallback onTap, {int badge = 0}) {
    final selected = _menuOption == section;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        color: selected ? AppColors.neonCyan.withValues(alpha: 0.1) : Colors.transparent,
        child: Row(
          children: [
            Icon(icon, color: selected ? AppColors.neonCyan : AppColors.textSecondary, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label, style: TextStyle(color: selected ? AppColors.neonCyan : AppColors.textPrimary, fontSize: 14)),
            ),
            if (badge > 0) Badge(label: Text('$badge'), backgroundColor: AppColors.neonRed),
          ],
        ),
      ),
    );
  }

  Widget _desktopContent() {
    final chatId = _chatId;
    return switch (_section) {
      HomeSection.settings => SettingsScreen(onClose: () => _go(HomeSection.conversations)),
      HomeSection.menu => switch (_menuOption) {
        HomeSection.downloads => const DownloadsView(),
        HomeSection.apps => AppsDashboard(onOpenChat: _openChat, onOpenServers: () => _openServers(desktop: true)),
        _ => const LibraryView(),
      },
      HomeSection.library => const LibraryView(),
      HomeSection.downloads => const DownloadsView(),
      HomeSection.apps => AppsDashboard(onOpenChat: _openChat, onOpenServers: () => _openServers(desktop: true)),
      HomeSection.conversations when chatId != null => ChatArea(key: ValueKey('chat_$chatId'), peerId: chatId),
      _ => FriendsDashboard(onMessage: _openChat),
    };
  }

  Widget _desktop() {
    final preferences = ref.read(appPreferencesProvider);
    final serverId = _serverId;
    return Row(
      children: [
        _rail(desktop: true),
        if (serverId != null)
          Expanded(
            child: ServerView(key: ValueKey('server_$serverId'), serverId: serverId, onLeft: () => _openServer(null, desktop: true)),
          )
        else ...[
          ResizablePanel(
            id: 'dms',
            initialWidth: preferences.panelWidth('dms', 300),
            onWidthChanged: (width) => preferences.setPanelWidth('dms', width),
            child: DmsSidebar(
              section: _section,
              selectedChatId: _chatId,
              onOpenChat: _openChat,
              onSection: _go,
              onOpenServer: (id) => _openServer(id, desktop: true),
            ),
          ),
          if (_section == HomeSection.menu) ...[
            VerticalDivider(width: 1, color: AppColors.border),
            _menuPanel(),
            VerticalDivider(width: 1, color: AppColors.border),
          ],
          Expanded(child: _desktopContent()),
        ],
      ],
    );
  }

  Widget _mobile() {
    final chatId = _chatId;
    final serverId = _serverId;
    return switch (_section) {
      HomeSection.conversations when chatId != null => ChatArea(key: ValueKey('chat_$chatId'), peerId: chatId, onBack: _closeChat),
      HomeSection.conversations => DmsSidebar(section: _section, selectedChatId: null, onOpenChat: _openChat, onSection: _go, mobile: true),
      HomeSection.friends => FriendsDashboard(onMessage: _openChat),
      HomeSection.calls => CallHistoryView(onCall: _callBack),
      HomeSection.menu => MobileMenu(
        onSettings: () => _go(HomeSection.settings),
        onLibrary: () => _go(HomeSection.library),
        onDownloads: () => _go(HomeSection.downloads),
        onApps: () => _go(HomeSection.apps),
      ),
      HomeSection.settings => SettingsScreen(onClose: _back),
      HomeSection.library => const LibraryView(showHeader: false),
      HomeSection.downloads => const DownloadsView(showHeader: false),
      HomeSection.apps => AppsDashboard(onOpenChat: _openChat, onOpenServers: () => _openServers(desktop: false)),
      HomeSection.servers when serverId != null => SafeArea(
        bottom: false,
        child: ServerView(key: ValueKey('server_$serverId'), serverId: serverId, onLeft: _back, onBack: _back),
      ),
      HomeSection.servers => DmsSidebar(section: HomeSection.conversations, selectedChatId: null, onOpenChat: _openChat, onSection: _go, mobile: true),
    };
  }

  Widget _title(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: AppColors.neonCyan, size: 22),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 20),
        ),
      ),
    ],
  );

  Widget get _profileButton => IconButton(
    key: const ValueKey('mobile_profile'),
    tooltip: tx(en: 'My profile', pt: 'Meu Perfil', es: 'Mi perfil'),
    icon: const OwnAvatar(),
    onPressed: () => showMobileProfileSheet(context),
  );

  Widget get _backButton => IconButton(
    key: const ValueKey('mobile_back'),
    tooltip: tx(en: 'Back', pt: 'Voltar', es: 'Volver'),
    icon: Icon(Icons.arrow_back, color: AppColors.textPrimary),
    onPressed: _back,
  );

  PreferredSizeWidget? _appBar() {
    if (_chatId != null || (_section == HomeSection.servers && _serverId != null)) return null;
    AppBar bar({Widget? leading, required Widget title, List<Widget> actions = const []}) => AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: AppColors.serverBackground,
      elevation: 0,
      leading: leading,
      title: title,
      titleSpacing: 0,
      centerTitle: false,
      actions: actions,
    );
    return switch (_section) {
      HomeSection.servers => bar(
        leading: _backButton,
        title: _title(Icons.dns_outlined, ref.watch(serversControllerProvider).byId(_serverId)?.name ?? tx(en: 'Servers', pt: 'Servidores', es: 'Servidores')),
      ),
      HomeSection.friends => bar(
        title: _title(Icons.people_outline, tx(en: 'Friends', pt: 'Amigos', es: 'Amigos')),
        actions: [
          IconButton(
            key: const ValueKey('mobile_add_friend'),
            icon: Icon(Icons.person_add_alt_1, color: AppColors.neonCyan),
            tooltip: tx(en: 'Add friend', pt: 'Adicionar Amigo', es: 'Agregar amigo'),
            onPressed: () => showAddFriendDialog(context),
          ),
          _profileButton,
        ],
      ),
      HomeSection.calls => bar(
        title: _title(Icons.call, tx(en: 'Calls', pt: 'Chamadas', es: 'Llamadas')),
        actions: [
          if (ref.watch(chatControllerProvider.select((chat) => chat.calls.isNotEmpty)))
            IconButton(
              key: const ValueKey('calls_clear'),
              tooltip: tx(en: 'Clear call history', pt: 'Limpar histórico de chamadas', es: 'Borrar historial de llamadas'),
              icon: Icon(Icons.delete_sweep_outlined, color: AppColors.textMuted),
              onPressed: _clearCalls,
            ),
          _profileButton,
        ],
      ),
      HomeSection.settings => bar(
        leading: _backButton,
        title: _title(Icons.settings, tx(en: 'Settings', pt: 'Configurações', es: 'Configuración')),
        actions: [_profileButton],
      ),
      HomeSection.menu => bar(
        title: _title(Icons.grid_view_rounded, tx(en: 'Menu', pt: 'Menu', es: 'Menú')),
        actions: [_profileButton],
      ),
      HomeSection.library => bar(
        leading: _backButton,
        title: _title(Icons.perm_media_rounded, tx(en: 'Media', pt: 'Mídias', es: 'Medios')),
        actions: [_profileButton],
      ),
      HomeSection.downloads => bar(
        leading: _backButton,
        title: _title(Icons.download_rounded, tx(en: 'Downloads', pt: 'Downloads', es: 'Descargas')),
        actions: [_profileButton],
      ),
      HomeSection.apps => bar(
        leading: _backButton,
        title: _title(Icons.apps_rounded, tx(en: 'Apps', pt: 'Apps', es: 'Apps')),
        actions: [_profileButton],
      ),
      HomeSection.conversations => bar(
        leading: IconButton(
          key: const ValueKey('mobile_servers'),
          tooltip: tx(en: 'Servers', pt: 'Servidores', es: 'Servidores'),
          icon: Badge(
            isLabelVisible: ref.watch(serverUnreadProvider).isNotEmpty,
            backgroundColor: AppColors.neonRed,
            smallSize: 9,
            child: Icon(Icons.dns_outlined, color: AppColors.textPrimary),
          ),
          onPressed: () => _scaffold.currentState?.openDrawer(),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(key: const ValueKey('home_logo_assistant'), onLongPress: _openAssistant, child: const AppLogo(size: 26)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'NullPeer',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 20, letterSpacing: 0.5),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('home_assistant_button'),
            tooltip: tx(en: 'Assistant', pt: 'Assistente', es: 'Asistente'),
            icon: Icon(Icons.auto_awesome, color: AppColors.neonCyan),
            onPressed: _openAssistant,
          ),
          _profileButton,
        ],
      ),
    };
  }

  Widget? _bottomBar() {
    if (_chatId != null || _section == HomeSection.servers) return null;
    final unread = ref.watch(chatControllerProvider.select((chat) => chat.totalUnread));
    final pending = ref.watch(friendsProvider.select((state) => state.incoming.length));
    final missed = ref.watch(chatControllerProvider.select((chat) => chat.missedCalls));
    Widget badge(int count, IconData icon) => count > 0 ? Badge(label: Text('$count'), backgroundColor: AppColors.neonRed, child: Icon(icon)) : Icon(icon);
    final index = switch (_section) {
      HomeSection.calls => 1,
      HomeSection.friends => 2,
      HomeSection.menu || HomeSection.settings || HomeSection.library || HomeSection.downloads || HomeSection.apps => 3,
      _ => 0,
    };
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border, width: 0.8)),
      ),
      child: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        backgroundColor: AppColors.serverBackground,
        selectedItemColor: AppColors.neonCyan,
        unselectedItemColor: AppColors.textSecondary,
        currentIndex: index,
        onTap: (selected) => _go(const [HomeSection.conversations, HomeSection.calls, HomeSection.friends, HomeSection.menu][selected]),
        items: [
          BottomNavigationBarItem(
            icon: KeyedSubtree(key: const ValueKey('tab_chats'), child: badge(unread, Icons.chat_bubble_outline)),
            activeIcon: const Icon(Icons.chat_bubble),
            label: tx(en: 'Chats', pt: 'Conversas', es: 'Chats'),
          ),
          BottomNavigationBarItem(
            icon: KeyedSubtree(key: const ValueKey('tab_calls'), child: badge(missed, Icons.call_outlined)),
            activeIcon: const Icon(Icons.call),
            label: tx(en: 'Calls', pt: 'Chamadas', es: 'Llamadas'),
          ),
          BottomNavigationBarItem(
            icon: KeyedSubtree(key: const ValueKey('tab_friends'), child: badge(pending, Icons.people_outline)),
            activeIcon: const Icon(Icons.people),
            label: tx(en: 'Friends', pt: 'Amigos', es: 'Amigos'),
          ),
          BottomNavigationBarItem(
            icon: const Icon(Icons.grid_view_outlined, key: ValueKey('tab_menu')),
            activeIcon: const Icon(Icons.grid_view_rounded),
            label: tx(en: 'Menu', pt: 'Menu', es: 'Menú'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(chatNavigationProvider, (_, peerId) {
      if (peerId == null) return;
      _openChat(peerId);
      ref.read(chatNavigationProvider.notifier).consumed();
    });
    final desktop = MediaQuery.sizeOf(context).width >= HomeScreen.desktopBreakpoint;
    return PopScope(
      canPop: desktop || _canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        key: _scaffold,
        backgroundColor: AppColors.serverBackground,
        appBar: desktop ? null : _appBar(),
        drawer: desktop
            ? null
            : SizedBox(
                width: 80,
                child: Drawer(
                  backgroundColor: AppColors.serverBackground,
                  child: SafeArea(child: _rail(desktop: false)),
                ),
              ),
        bottomNavigationBar: desktop ? null : _bottomBar(),
        floatingActionButton: !desktop && _section == HomeSection.conversations && _chatId == null
            ? FloatingActionButton(
                key: const ValueKey('new_chat'),
                heroTag: 'new_chat',
                tooltip: tx(en: 'New chat', pt: 'Nova Conversa', es: 'Nuevo chat'),
                backgroundColor: AppColors.cyanSecondary,
                foregroundColor: AppColors.textPrimary,
                elevation: 4,
                onPressed: () => showStartChatSheet(context, onOpen: _openChat),
                child: const Icon(Icons.chat),
              )
            : null,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: desktop
                  ? _desktop()
                  : Column(
                      children: [
                        ?_callBar(),
                        Expanded(child: _mobile()),
                      ],
                    ),
            ),
            const IncomingCallLayer(),
            const GroupIncomingLayer(),
          ],
        ),
      ),
    );
  }
}

class _HomeAppGates implements AppGates {
  _HomeAppGates(this._state);

  final _HomeScreenState _state;

  @override
  AccessibilityPrefs get prefs => AccessibilityService().prefs;

  @override
  Future<void> setPrefs(AccessibilityPrefs p) => AccessibilityService().set(p);

  @override
  Future<void> downloadTranscriptionModel(String id) async {
    final model = transcriptionModel(id == 'small' ? 'accurate' : 'fast');
    if (model == null) return;
    final store = ModelStore();
    final download = ModelDownload(model);
    try {
      await store.download(download);
    } catch (_) {}
  }

  @override
  bool transcriptionModelDownloaded(String id) => false;

  @override
  Future<void> openChat(String target) async {
    final contacts = _state.ref.read(contactsProvider);
    final targetLower = target.toLowerCase();
    final match = contacts.where((c) => c.name.toLowerCase().contains(targetLower) || c.id.toLowerCase() == targetLower).firstOrNull;
    final peerId = match?.id ?? target;
    _state._openChat(peerId);
  }

  @override
  Future<void> startCall(String target, {bool video = false}) async {
    final contacts = _state.ref.read(contactsProvider);
    final targetLower = target.toLowerCase();
    final match = contacts.where((c) => c.name.toLowerCase().contains(targetLower) || c.id.toLowerCase() == targetLower).firstOrNull;
    final peerId = match?.id ?? target;
    await _state._callBack(peerId, video ? CallKind.video : CallKind.voice);
  }

  @override
  Future<void> createServer(String name) async {
    try {
      final (serverId, _) = await _state.ref.read(serversControllerProvider.notifier).create(name, '');
      if (serverId != null && _state.mounted) {
        final desktop = MediaQuery.of(_state.context).size.width >= HomeScreen.desktopBreakpoint;
        _state._openServer(serverId, desktop: desktop);
      }
    } catch (_) {}
  }
}
