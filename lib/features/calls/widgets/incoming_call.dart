import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../chat/providers/chat_providers.dart';
import '../../home/home_navigation.dart';
import '../models/call.dart';
import '../providers/call_providers.dart';

class IncomingCallLayer extends ConsumerWidget {
  const IncomingCallLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final call = ref.watch(callControllerProvider);
    if (call == null || !call.ringing) return const SizedBox.shrink();
    final contact = ref.watch(contactProvider(call.peerId));
    final name = contact?.name ?? tx(en: 'Friend', pt: 'Amigo', es: 'Amigo');
    final controller = ref.read(callControllerProvider.notifier);
    if (call.minimized) {
      return Positioned(
        top: 8,
        left: 8,
        right: 8,
        child: _MinimizedIncoming(
          name: name,
          kind: call.kind,
          onRestore: () => controller.minimize(false),
          onAccept: () {
            ref.read(chatNavigationProvider.notifier).open(call.peerId);
            controller.accept();
          },
          onDecline: controller.decline,
        ),
      );
    }
    return Positioned.fill(
      child: IncomingCallScreen(
        name: name,
        italic: contact?.nicknamed ?? false,
        photo: contact?.photo,
        kind: call.kind,
        onAccept: () {
          ref.read(chatNavigationProvider.notifier).open(call.peerId);
          controller.accept();
        },
        onDecline: controller.decline,
        onMinimize: () => controller.minimize(true),
      ),
    );
  }
}

class IncomingCallScreen extends StatefulWidget {
  const IncomingCallScreen({
    super.key,
    required this.name,
    required this.kind,
    required this.onAccept,
    required this.onDecline,
    this.onMinimize,
    this.photo,
    this.italic = false,
    this.subtitle,
  });

  final String name;
  final bool italic;
  final Uint8List? photo;
  final CallKind kind;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback? onMinimize;
  final String? subtitle;

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Widget _ring(double progress) => Opacity(
    opacity: (1 - progress) * 0.45,
    child: Transform.scale(
      scale: 1.0 + progress * 0.9,
      child: Container(
        width: 128,
        height: 128,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.neonCyan, width: 2),
        ),
      ),
    ),
  );

  Widget _button({required Key key, required IconData icon, required Color color, required String label, required VoidCallback onTap}) => MergeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            key: key,
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 76, height: 76, child: Icon(icon, color: Colors.white, size: 34)),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          label,
          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Material(
    key: const ValueKey('incoming_call'),
    color: AppColors.background,
    child: SafeArea(
      child: Column(
        children: [
          Align(
            alignment: Alignment.topRight,
            child: widget.onMinimize == null
                ? const SizedBox(height: 48)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                    child: IconButton(
                      key: const ValueKey('incoming_call_minimize'),
                      tooltip: tx(
                        en: 'Minimize (the call keeps ringing)',
                        pt: 'Minimizar (a chamada continua tocando)',
                        es: 'Minimizar (la llamada sigue sonando)',
                      ),
                      icon: const Icon(Icons.close_fullscreen_rounded, color: Colors.white70, size: 24),
                      onPressed: widget.onMinimize,
                    ),
                  ),
          ),
          Text(widget.subtitle ?? incomingLabel(widget.kind), style: const TextStyle(color: Colors.white70, fontSize: 15, letterSpacing: 0.4)),
          const Spacer(),
          SizedBox(
            width: 220,
            height: 220,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, _) => Stack(alignment: Alignment.center, children: [_ring(_pulse.value), _ring((_pulse.value + 0.5) % 1.0)]),
                ),
                AppAvatar(photo: widget.photo, name: widget.name, radius: 60),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              widget.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold, fontStyle: widget.italic ? FontStyle.italic : FontStyle.normal),
            ),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _button(
                  key: const ValueKey('incoming_call_decline'),
                  icon: Icons.call_end_rounded,
                  color: AppColors.neonRed,
                  label: tx(en: 'Decline', pt: 'Recusar', es: 'Rechazar'),
                  onTap: widget.onDecline,
                ),
                _button(
                  key: const ValueKey('incoming_call_accept'),
                  icon: widget.kind == CallKind.video ? Icons.videocam_rounded : Icons.call_rounded,
                  color: const Color(0xFF00C853),
                  label: tx(en: 'Answer', pt: 'Atender', es: 'Contestar'),
                  onTap: widget.onAccept,
                ),
              ],
            ),
          ),
          const SizedBox(height: 64),
        ],
      ),
    ),
  );
}

class _MinimizedIncoming extends StatelessWidget {
  const _MinimizedIncoming({required this.name, required this.kind, required this.onRestore, required this.onAccept, required this.onDecline});

  final String name;
  final CallKind kind;
  final VoidCallback onRestore;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Material(
      color: const Color(0xFF16181F),
      elevation: 8,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const ValueKey('incoming_call_restore'),
        borderRadius: BorderRadius.circular(14),
        onTap: onRestore,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(
            children: [
              const Icon(Icons.call_rounded, color: Color(0xFF00E676)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  kind == CallKind.video
                      ? tx(en: 'Video call from $name', pt: 'Chamada de vídeo de $name', es: 'Videollamada de $name')
                      : tx(en: 'Voice call from $name', pt: 'Chamada de voz de $name', es: 'Llamada de voz de $name'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                key: const ValueKey('incoming_call_banner_decline'),
                tooltip: tx(en: 'Decline', pt: 'Recusar', es: 'Rechazar'),
                icon: const Icon(Icons.call_end_rounded, color: Color(0xFFE53935)),
                onPressed: onDecline,
              ),
              IconButton(
                key: const ValueKey('incoming_call_banner_accept'),
                tooltip: tx(en: 'Answer', pt: 'Atender', es: 'Contestar'),
                icon: const Icon(Icons.call_rounded, color: Color(0xFF00C853)),
                onPressed: onAccept,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
