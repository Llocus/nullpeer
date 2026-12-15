import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/accessibility/accessibility_service.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../widgets/app_logo.dart';
import '../../servers/models/server.dart';
import '../../../core/ui/decoded_images.dart';

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.characters.first.toUpperCase();
  return (parts.first.characters.first + parts[1].characters.first).toUpperCase();
}

class ServerRail extends StatelessWidget {
  const ServerRail({
    super.key,
    required this.servers,
    required this.selectedId,
    required this.onDirectMessages,
    required this.onServer,
    required this.onAddServer,
    this.onAssistant,
    this.onReorder,
    this.width = 72,
    this.unreadDirect = 0,
    this.unreadServers = const {},
  });

  final List<Server> servers;
  final String? selectedId;
  final VoidCallback onDirectMessages;
  final ValueChanged<String> onServer;
  final VoidCallback onAddServer;
  final VoidCallback? onAssistant;
  final ValueChanged<List<String>>? onReorder;
  final double width;
  final int unreadDirect;
  final Map<String, int> unreadServers;

  @override
  Widget build(BuildContext context) {
    final directSelected = selectedId == null;
    final directLabel = tx(en: 'Direct messages', pt: 'Mensagens diretas', es: 'Mensajes directos');
    return Container(
      width: width,
      color: AppColors.serverBackground,
      child: Column(
        children: [
          const SizedBox(height: 12),
          Semantics(
            button: true,
            selected: directSelected,
            label: directLabel,
            child: Tooltip(
              message: directLabel,
              child: InkWell(
                key: const ValueKey('rail_direct'),
                onTap: onDirectMessages,
                onLongPress: onAssistant,
                borderRadius: BorderRadius.circular(directSelected ? 16 : 24),
                child: SizedBox(
                  width: 56,
                  height: 52,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(directSelected ? 16 : 24),
                          border: Border.all(color: directSelected ? AppColors.neonCyan : Colors.transparent, width: 2),
                        ),
                        alignment: Alignment.center,
                        child: const AppLogo(size: 28),
                      ),
                      if (unreadDirect > 0) Positioned(right: 0, bottom: 0, child: UnreadBadge(unreadDirect, key: const ValueKey('rail_direct_unread'))),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Container(width: 32, height: 2, color: AppColors.border),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                if (servers.isNotEmpty)
                  Theme(
                    data: Theme.of(context).copyWith(canvasColor: Colors.transparent),
                    child: ReorderableListView(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      buildDefaultDragHandles: false,
                      onReorderItem: (oldIndex, newIndex) {
                        final copy = List<Server>.from(servers);
                        final item = copy.removeAt(oldIndex);
                        copy.insert(newIndex, item);
                        onReorder?.call(copy.map((s) => s.id).toList());
                      },
                      children: [
                        for (var i = 0; i < servers.length; i++)
                          ReorderableDragStartListener(
                            key: ValueKey('rail_${servers[i].id}'),
                            index: i,
                            child: ServerIcon(
                              server: servers[i],
                              selected: selectedId == servers[i].id,
                              unread: unreadServers[servers[i].id] ?? 0,
                              onTap: () => onServer(servers[i].id),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 4),
                Center(
                  child: Tooltip(
                    message: tx(en: 'Create or join a server', pt: 'Criar ou entrar em um servidor', es: 'Crear o unirse a un servidor'),
                    child: InkWell(
                      key: const ValueKey('rail_add'),
                      onTap: onAddServer,
                      borderRadius: BorderRadius.circular(24),
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(24)),
                        child: const Icon(Icons.add, color: AppColors.addServer, size: 26),
                      ),
                    ),
                  ),
                ),
                if (onAssistant != null) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: Tooltip(
                      message: tx(en: 'Assistant', pt: 'Assistente', es: 'Asistente'),
                      child: InkWell(
                        key: const ValueKey('rail_assistant'),
                        onTap: onAssistant,
                        borderRadius: BorderRadius.circular(24),
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(24)),
                          child: Icon(Icons.auto_awesome, color: AppColors.neonCyan, size: 22),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ServerIcon extends StatefulWidget {
  const ServerIcon({super.key, required this.server, required this.selected, required this.onTap, this.unread = 0});

  final Server server;
  final bool selected;
  final VoidCallback onTap;
  final int unread;

  @override
  State<ServerIcon> createState() => _ServerIconState();
}

class _ServerIconState extends State<ServerIcon> {
  bool _hover = false;

  ImageProvider? _imageProvider(String icon) {
    if (icon.isEmpty) return null;
    try {
      if (icon.startsWith('http://') || icon.startsWith('https://')) return NetworkImage(icon);
      final bytes = DecodedImages.of(icon);
      return bytes == null ? null : ResizeImage(MemoryImage(bytes), width: 192);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context) || AccessibilityService().prefs.reduceMotion;
    final duration = still ? Duration.zero : const Duration(milliseconds: 140);
    final square = widget.selected || _hover;
    final pill = widget.selected ? 36.0 : (_hover ? 20.0 : (widget.unread > 0 ? 8.0 : 0.0));
    final iconImage = _imageProvider(widget.server.icon);
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.server.name,
      child: Tooltip(
        message: widget.server.name,
        preferBelow: false,
        triggerMode: defaultTargetPlatform == TargetPlatform.android ? TooltipTriggerMode.longPress : TooltipTriggerMode.manual,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: widget.onTap,
            behavior: HitTestBehavior.opaque,
            child: SizedBox(
              width: 72,
              height: 52,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    left: 0,
                    child: AnimatedContainer(
                      duration: duration,
                      width: 4,
                      height: pill,
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary,
                        borderRadius: BorderRadius.horizontal(right: Radius.circular(4)),
                      ),
                    ),
                  ),
                  AnimatedContainer(
                    duration: duration,
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.forId(widget.server.id),
                      borderRadius: BorderRadius.circular(square ? 16 : 24),
                      image: iconImage != null ? DecorationImage(image: iconImage, fit: BoxFit.cover) : null,
                    ),
                    child: iconImage == null
                        ? Text(
                            initialsOf(widget.server.name),
                            style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 16),
                          )
                        : null,
                  ),
                  if (widget.unread > 0) Positioned(right: 8, bottom: 2, child: UnreadBadge(widget.unread)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class UnreadBadge extends StatelessWidget {
  const UnreadBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: AppColors.neonRed,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.serverBackground, width: 2),
    ),
    child: Text(
      count > 99 ? '99+' : '$count',
      style: TextStyle(color: AppColors.textPrimary, fontSize: 10, fontWeight: FontWeight.w700),
    ),
  );
}
