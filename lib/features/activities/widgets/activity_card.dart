import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../chat/models/message_content.dart';
import '../../groups/widgets/group_member.dart';
import '../games/activity_rules.dart';
import '../games/word_game.dart';
import '../providers/activity_providers.dart';
import '../services/activity_service.dart';
import 'activity_panel.dart';

class ActivityConversation extends InheritedWidget {
  const ActivityConversation({super.key, required this.conversation, required super.child});

  final String conversation;

  static String? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ActivityConversation>()?.conversation;

  @override
  bool updateShouldNotify(ActivityConversation oldWidget) => oldWidget.conversation != conversation;
}

IconData activityIcon(String kind) => switch (kind) {
  'chess' => Icons.castle_outlined,
  'checkers' => Icons.circle_outlined,
  'ticTacToe' => Icons.grid_3x3_rounded,
  'word' => Icons.abc_rounded,
  _ => Icons.draw_outlined,
};

class ActivityCard extends ConsumerWidget {
  const ActivityCard({super.key, required this.content, required this.host, required this.mine, this.hostName});

  final ActivityContent content;
  final String host;
  final bool mine;
  final String? hostName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(activityControllerProvider)[content.id];
    final conversation = ActivityConversation.of(context);
    final hostName = this.hostName ?? ref.watch(groupMemberProvider(host)).name;
    final ended = session?.status == ActivityStatus.ended;
    final (label, enabled) = switch (session?.status) {
      ActivityStatus.ended => (tx(en: 'Ended', pt: 'Encerrada', es: 'Terminada'), false),
      ActivityStatus.joining => (tx(en: 'Connecting...', pt: 'Conectando...', es: 'Conectando...'), true),
      ActivityStatus.active => (tx(en: 'Open', pt: 'Abrir', es: 'Abrir'), true),
      null =>
        mine ? (tx(en: 'Unavailable', pt: 'Indisponível', es: 'No disponible'), false) : (tx(en: 'Join', pt: 'Entrar', es: 'Unirse'), conversation != null),
    };
    Future<void> open() async {
      if (session == null && conversation != null) {
        await ref.read(activityControllerProvider.notifier).join(content, host: host, conversation: conversation);
      } else if (session != null && session.status == ActivityStatus.joining) {
        await ref.read(activityControllerProvider.notifier).join(content, host: host, conversation: session.conversation);
      }
      if (context.mounted) await showActivityPanel(context, content.id);
    }

    final language = content.language.isEmpty || !wordLanguages.contains(content.language) ? '' : ' · ${content.language.toUpperCase()}';
    return Container(
      key: ValueKey('activity_card_${content.id}'),
      width: 260,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: mine ? AppColors.neonCyan.withValues(alpha: 0.08) : AppColors.bubbleFriend,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.neonCyan.withValues(alpha: ended ? 0.15 : 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: AppColors.neonCyan.withValues(alpha: 0.15),
                child: Icon(activityIcon(content.kind), color: AppColors.neonCyan, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${ActivityContent.activityName(content.kind)}$language',
                      style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      mine
                          ? tx(en: 'You started an activity', pt: 'Você iniciou uma atividade', es: 'Iniciaste una actividad')
                          : tx(en: '$hostName invited you', pt: '$hostName convidou você', es: '$hostName te invitó'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (session?.state case final state?
              when session!.type == ActivityType.chess || session.type == ActivityType.checkers || session.type == ActivityType.ticTacToe)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                state['winner'] == ''
                    ? tx(
                        en: '${(state['moves'] as List?)?.length ?? 0} moves',
                        pt: '${(state['moves'] as List?)?.length ?? 0} lances',
                        es: '${(state['moves'] as List?)?.length ?? 0} movimientos',
                      )
                    : reasonText(state['reason'] as String),
                style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
              ),
            ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: ValueKey('activity_open_${content.id}'),
              onPressed: enabled ? open : null,
              style: FilledButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: Colors.black),
              child: Text(label),
            ),
          ),
        ],
      ),
    );
  }
}

Future<(ActivityType, String)?> pickActivity(BuildContext context) => showModalBottomSheet<(ActivityType, String)>(
  context: context,
  backgroundColor: AppColors.surfaceElevated,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
  builder: (sheetContext) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            tx(en: 'Start an activity', pt: 'Iniciar uma atividade', es: 'Iniciar una actividad'),
            style: TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        for (final type in ActivityType.values)
          if (type == ActivityType.word)
            for (final language in wordLanguages)
              ListTile(
                key: ValueKey('activity_pick_word_$language'),
                leading: Icon(activityIcon(type.name), color: AppColors.neonCyan),
                title: Text('${ActivityContent.activityName(type.name)} · ${language.toUpperCase()}', style: TextStyle(color: AppColors.textPrimary)),
                onTap: () => Navigator.pop(sheetContext, (type, language)),
              )
          else
            ListTile(
              key: ValueKey('activity_pick_${type.name}'),
              leading: Icon(activityIcon(type.name), color: AppColors.neonCyan),
              title: Text(ActivityContent.activityName(type.name), style: TextStyle(color: AppColors.textPrimary)),
              onTap: () => Navigator.pop(sheetContext, (type, '')),
            ),
      ],
    ),
  ),
);

Future<void> showActivityPicker(BuildContext context, WidgetRef ref, String conversation) async {
  final choice = await pickActivity(context);
  if (choice == null || !context.mounted) return;
  final session = await ref.read(activityControllerProvider.notifier).create(conversation, choice.$1, language: choice.$2);
  if (session != null && context.mounted) await showActivityPanel(context, session.id);
}
