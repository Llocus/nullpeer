import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/time/network_clock.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/services/peer_transport.dart';

class ConnectionSection extends ConsumerStatefulWidget {
  const ConnectionSection({super.key});

  static String routeLabel(LinkRoute route) => switch (route) {
    LinkRoute.direct => tx(en: 'Direct', pt: 'Direto', es: 'Directo'),
    LinkRoute.relayed => tx(en: 'Relayed (slower)', pt: 'Intermediado (mais lento)', es: 'Retransmitido (más lento)'),
    LinkRoute.connecting => tx(en: 'Connecting', pt: 'Conectando', es: 'Conectando'),
    LinkRoute.server => tx(en: 'Through the server', pt: 'Pelo servidor', es: 'Por el servidor'),
    LinkRoute.failing => tx(en: 'Unreachable', pt: 'Sem conexão', es: 'Sin conexión'),
    LinkRoute.idle => tx(en: 'Idle', pt: 'Inativo', es: 'Inactivo'),
  };

  static Color routeColor(LinkRoute route) => switch (route) {
    LinkRoute.direct => AppColors.neonGreen,
    LinkRoute.relayed || LinkRoute.server => AppColors.statusAway,
    LinkRoute.failing => AppColors.neonRed,
    LinkRoute.connecting || LinkRoute.idle => AppColors.textMuted,
  };

  static String report({
    required List<LinkReport> links,
    required bool relayConnected,
    required String Function(String userId) nameOf,
    required String ownId,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final lines = [
      'NullPeer connection report ${at.toUtc().toIso8601String()}',
      'server: ${relayConnected ? 'connected' : 'disconnected'}',
      'clock offset: ${NetworkClock.offset.inSeconds}s',
      for (final link in links)
        [
          link.userId == ownId ? 'me' : nameOf(link.userId),
          link.deviceId.length > 8 ? link.deviceId.substring(0, 8) : link.deviceId,
          link.route.name,
          if (link.rtt != null) '${link.rtt!.inMilliseconds}ms',
          if (link.failures > 0) 'failures=${link.failures}',
          if (link.retryAt != null && link.retryAt!.isAfter(at)) 'retry in ${link.retryAt!.difference(at).inSeconds}s',
        ].join(' '),
    ];
    return lines.join('\n');
  }

  @override
  ConsumerState<ConnectionSection> createState() => _ConnectionSectionState();
}

class _ConnectionSectionState extends ConsumerState<ConnectionSection> {
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    final controller = ref.read(chatControllerProvider.notifier)..measureDelays();
    _refresh = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted) return;
      controller.measureDelays();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(chatControllerProvider.notifier);
    final ownId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final state = ref.watch(chatControllerProvider);
    final links = controller.connectionReport();
    final relay = controller.relayConnected;
    String nameOf(String userId) {
      if (userId == ownId) return tx(en: 'Your other device', pt: 'Seu outro aparelho', es: 'Tu otro dispositivo');
      final name = state.profileOf(userId).displayName;
      return name.isEmpty ? userId.substring(0, userId.length > 8 ? 8 : userId.length) : name;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.circle, size: 10, color: relay ? AppColors.neonGreen : AppColors.neonRed),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                relay
                    ? tx(en: 'Connected to the server', pt: 'Conectado ao servidor', es: 'Conectado al servidor')
                    : tx(en: 'No connection to the server', pt: 'Sem conexão com o servidor', es: 'Sin conexión con el servidor'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (links.isEmpty)
          Text(
            tx(en: 'No friend connected right now.', pt: 'Nenhum amigo conectado agora.', es: 'Ningún amigo conectado ahora.'),
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        for (final link in links)
          Padding(
            key: ValueKey('connection_${link.userId}_${link.deviceId}'),
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(child: Text(nameOf(link.userId), overflow: TextOverflow.ellipsis)),
                if (link.rtt != null) Text('${link.rtt!.inMilliseconds} ms  ', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                Text(ConnectionSection.routeLabel(link.route), style: TextStyle(color: ConnectionSection.routeColor(link.route), fontSize: 12)),
              ],
            ),
          ),
        const SizedBox(height: 8),
        TextButton.icon(
          key: const ValueKey('connection_copy_report'),
          icon: const Icon(Icons.copy, size: 16),
          label: Text(tx(en: 'Copy report', pt: 'Copiar relatório', es: 'Copiar informe')),
          onPressed: () async {
            final text = ConnectionSection.report(links: links, relayConnected: relay, nameOf: nameOf, ownId: ownId);
            await Clipboard.setData(ClipboardData(text: text));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(tx(en: 'Report copied', pt: 'Relatório copiado', es: 'Informe copiado')),
              ),
            );
          },
        ),
      ],
    );
  }
}
