import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../chat/providers/chat_providers.dart';
import '../models/call.dart';
import 'active_call.dart';

class CallHistoryView extends ConsumerStatefulWidget {
  const CallHistoryView({super.key, required this.onCall});

  final void Function(String peerId, CallKind kind) onCall;

  @override
  ConsumerState<CallHistoryView> createState() => _CallHistoryViewState();
}

class _CallHistoryViewState extends ConsumerState<CallHistoryView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(chatControllerProvider.notifier).markCallsSeen();
    });
  }

  String _when(DateTime at) {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final days = DateTime(now.year, now.month, now.day).difference(DateTime(at.year, at.month, at.day)).inDays;
    if (days == 0) return '${two(at.hour)}:${two(at.minute)}';
    if (days == 1) return tx(en: 'Yesterday', pt: 'Ontem', es: 'Ayer');
    return '${two(at.day)}/${two(at.month)}';
  }

  String _describe(CallRecord record) => switch (record.result) {
    CallResult.answered => () {
      final base = record.outgoing ? tx(en: 'Outgoing', pt: 'Feita', es: 'Realizada') : tx(en: 'Received', pt: 'Recebida', es: 'Recibida');
      return record.seconds > 0 ? '$base · ${formatCallDuration(Duration(seconds: record.seconds))}' : base;
    }(),
    CallResult.missed =>
      record.count > 1 ? '${tx(en: 'Missed', pt: 'Perdida', es: 'Perdida')} (${record.count})' : tx(en: 'Missed', pt: 'Perdida', es: 'Perdida'),
    CallResult.declined => record.outgoing ? tx(en: 'Declined', pt: 'Recusada', es: 'Rechazada') : tx(en: 'You declined', pt: 'Você recusou', es: 'Rechazaste'),
    CallResult.canceled => tx(en: 'Cancelled', pt: 'Cancelada', es: 'Cancelada'),
  };

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(chatControllerProvider.select((chat) => chat.calls));
    if (records.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.call_outlined, size: 64, color: AppColors.textMuted),
              const SizedBox(height: 16),
              Text(
                tx(en: 'No calls yet', pt: 'Nenhuma chamada ainda', es: 'Aún no hay llamadas'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                tx(
                  en: 'Calls you make or receive show up here.',
                  pt: 'As chamadas que você fizer ou receber aparecem aqui.',
                  es: 'Las llamadas que hagas o recibas aparecerán aquí.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textMuted, fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: records.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 76, color: AppColors.border),
      itemBuilder: (context, index) {
        final record = records[index];
        final contact = ref.watch(contactProvider(record.peerId));
        final group = ref.watch(chatControllerProvider.select((chat) => chat.groups[record.peerId]));
        final name = contact?.name ?? group?.name ?? tx(en: 'Unknown', pt: 'Desconhecido', es: 'Desconocido');
        final reachable = contact != null || (group != null && ref.read(chatControllerProvider).inGroup(record.peerId));
        final missed = record.missed;
        final accent = missed ? AppColors.neonRed : AppColors.neonCyan;
        final description = _describe(record);
        final video = record.kind == CallKind.video;
        return Dismissible(
          key: ValueKey('call_record_${record.at}_$index'),
          direction: DismissDirection.endToStart,
          background: Container(
            color: AppColors.neonRed.withValues(alpha: 0.2),
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            child: const Icon(Icons.delete_outline, color: AppColors.neonRed),
          ),
          onDismissed: (_) => ref.read(chatControllerProvider.notifier).deleteCall(index),
          child: Semantics(
            button: true,
            excludeSemantics: true,
            label: tx(
              en: '$name. $description. ${_when(record.date)}. ${video ? 'Video' : 'Voice'}. Tap to call back.',
              pt: '$name. $description. ${_when(record.date)}. ${video ? 'Vídeo' : 'Voz'}. Toque para ligar de volta.',
              es: '$name. $description. ${_when(record.date)}. ${video ? 'Vídeo' : 'Voz'}. Toca para devolver la llamada.',
            ),
            child: InkWell(
              key: ValueKey('call_history_$index'),
              onTap: reachable ? () => widget.onCall(record.peerId, CallKind.voice) : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 72),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      AppAvatar(photo: contact?.photo ?? group?.photoBytes, name: name, radius: 22),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: missed ? AppColors.neonRed : Colors.white,
                                fontSize: 16,
                                fontWeight: missed ? FontWeight.bold : FontWeight.w600,
                                fontStyle: contact?.nicknamed ?? false ? FontStyle.italic : null,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(record.outgoing ? Icons.call_made_rounded : Icons.call_received_rounded, size: 16, color: accent),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    description,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: missed ? AppColors.neonRed : AppColors.textMuted, fontSize: 13.5),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(_when(record.date), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                          const SizedBox(height: 6),
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: IconButton(
                              key: ValueKey('call_history_call_$index'),
                              tooltip: video ? tx(en: 'Video call', pt: 'Videochamada', es: 'Videollamada') : tx(en: 'Call', pt: 'Ligar', es: 'Llamar'),
                              icon: Icon(video ? Icons.videocam_rounded : Icons.call_rounded, color: AppColors.neonCyan),
                              onPressed: reachable ? () => widget.onCall(record.peerId, record.kind) : null,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
