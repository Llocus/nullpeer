import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/models/message_content.dart';
import '../../groups/widgets/group_member.dart';
import '../games/activity_rules.dart';
import '../providers/activity_providers.dart';
import '../services/activity_service.dart';
import 'activity_boards.dart';

Future<void> showActivityPanel(BuildContext context, String id) => showDialog<void>(
  context: context,
  builder: (_) => ActivityPanel(id: id),
);

String reasonText(String reason) => switch (reason) {
  'checkmate' => tx(en: 'Checkmate', pt: 'Xeque-mate', es: 'Jaque mate'),
  'stalemate' => tx(en: 'Stalemate', pt: 'Afogamento', es: 'Ahogado'),
  'material' => tx(en: 'Insufficient material', pt: 'Material insuficiente', es: 'Material insuficiente'),
  'fifty' => tx(en: '50-move rule', pt: 'Regra dos 50 lances', es: 'Regla de los 50 movimientos'),
  'repetition' => tx(en: 'Threefold repetition', pt: 'Repetição tripla', es: 'Triple repetición'),
  'resign' => tx(en: 'Resignation', pt: 'Desistência', es: 'Abandono'),
  'no_moves' => tx(en: 'No moves left', pt: 'Sem lances', es: 'Sin movimientos'),
  'quiet' => tx(en: '20 moves without captures', pt: '20 lances sem captura', es: '20 movimientos sin capturas'),
  'full' => tx(en: 'Board full', pt: 'Velha', es: 'Tablero lleno'),
  _ => '',
};

class ActivityPanel extends ConsumerWidget {
  const ActivityPanel({super.key, required this.id, this.embedded = false, this.nameOf});

  final String id;
  final bool embedded;
  final String Function(String userId)? nameOf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(activityControllerProvider)[id];
    final me = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final controller = ref.read(activityControllerProvider.notifier);
    String name(String user) =>
        user.isEmpty ? tx(en: 'Waiting...', pt: 'Aguardando...', es: 'Esperando...') : (nameOf?.call(user) ?? ref.watch(groupMemberProvider(user)).name);
    final size = MediaQuery.sizeOf(context);
    final width = size.width < 560 ? size.width - 24 : 520.0;
    Widget body;
    String status = '';
    final state = session?.state;
    if (session == null || state == null) {
      body = Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: AppColors.neonCyan),
            const SizedBox(height: 12),
            Text(
              tx(en: 'Connecting to the host...', pt: 'Conectando ao anfitrião...', es: 'Conectando con el anfitrión...'),
              style: const TextStyle(color: AppColors.textMuted),
            ),
          ],
        ),
      );
    } else {
      Future<void> send(Map<String, dynamic> action) async {
        await controller.act(id, action);
      }

      body = switch (session.type) {
        ActivityType.ticTacToe => TicTacToeBoard(state: state, me: me, onAction: send),
        ActivityType.chess => ChessBoard(state: state, me: me, onAction: send),
        ActivityType.checkers => CheckersBoard(state: state, me: me, onAction: send),
        ActivityType.word => WordBoard(
          state: state,
          me: me,
          guesses: session.guesses,
          answer: ActivityService.answerOf(session) ?? 'words',
          onGuess: (word) => controller.guess(id, word),
          names: name,
        ),
        ActivityType.whiteboard => WhiteboardCanvas(state: state, me: me, onAction: send),
      };
      final duel = session.type == ActivityType.ticTacToe || session.type == ActivityType.chess || session.type == ActivityType.checkers;
      if (duel) {
        final winner = state['winner'] as String;
        final reason = reasonText(state['reason'] as String);
        status = switch (winner) {
          'w' => tx(en: '${name(state['white'] as String)} won', pt: '${name(state['white'] as String)} venceu', es: '${name(state['white'] as String)} ganó'),
          'b' => tx(en: '${name(state['black'] as String)} won', pt: '${name(state['black'] as String)} venceu', es: '${name(state['black'] as String)} ganó'),
          'd' => tx(en: 'Draw', pt: 'Empate', es: 'Empate'),
          _ =>
            myTurn(session.type, state, me)
                ? tx(en: 'Your turn', pt: 'Sua vez', es: 'Tu turno')
                : tx(en: 'Waiting for the other player', pt: 'Aguardando o outro jogador', es: 'Esperando al otro jugador'),
        };
        if (reason.isNotEmpty && winner.isNotEmpty) status = '$status · $reason';
      }
    }
    final duel = session != null && state != null && {ActivityType.ticTacToe, ActivityType.chess, ActivityType.checkers}.contains(session.type);
    final playing = duel && (state['white'] == me || state['black'] == me);
    final finished = duel && state['winner'] != '';
    final content = SizedBox(
      width: width,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.sports_esports_rounded, color: AppColors.neonCyan),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    session == null ? '' : ActivityContent.activityName(session.type.name),
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
                if (!embedded)
                  IconButton(
                    key: const ValueKey('activity_close'),
                    tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                    icon: const Icon(Icons.close, color: Colors.white70),
                    onPressed: () => Navigator.pop(context),
                  ),
              ],
            ),
            if (duel)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    _Player(label: name(state['white'] as String), white: true),
                    const Spacer(),
                    _Player(label: name(state['black'] as String), white: false),
                  ],
                ),
              ),
            if (session?.status == ActivityStatus.ended)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  tx(en: 'This activity has ended.', pt: 'Esta atividade foi encerrada.', es: 'Esta actividad terminó.'),
                  style: const TextStyle(color: Colors.orangeAccent),
                ),
              ),
            IgnorePointer(ignoring: session?.status == ActivityStatus.ended, child: body),
            if (status.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  status,
                  key: const ValueKey('activity_status'),
                  style: const TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.w600),
                ),
              ),
            if (session != null && session.status != ActivityStatus.ended)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (playing && !finished && state['black'] != '')
                      OutlinedButton(
                        key: const ValueKey('activity_resign'),
                        onPressed: () => controller.act(id, {'t': 'resign'}),
                        child: Text(tx(en: 'Resign', pt: 'Desistir', es: 'Rendirse')),
                      ),
                    if (playing && finished)
                      FilledButton(
                        key: const ValueKey('activity_rematch'),
                        style: FilledButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: Colors.black),
                        onPressed: () => controller.act(id, {'t': 'restart'}),
                        child: Text(tx(en: 'Rematch', pt: 'Revanche', es: 'Revancha')),
                      ),
                    TextButton(
                      key: const ValueKey('activity_leave'),
                      onPressed: () async {
                        final navigator = Navigator.of(context);
                        await controller.leave(id);
                        if (!embedded) navigator.pop();
                      },
                      child: Text(
                        session.host == me
                            ? tx(en: 'End for everyone', pt: 'Encerrar para todos', es: 'Terminar para todos')
                            : tx(en: 'Leave', pt: 'Sair', es: 'Salir'),
                        style: const TextStyle(color: AppColors.neonRed),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    if (embedded) {
      return Material(
        key: const ValueKey('activity_embedded'),
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Center(child: content),
      );
    }
    return Dialog(backgroundColor: AppColors.surface, insetPadding: const EdgeInsets.all(12), child: content);
  }
}

class _Player extends StatelessWidget {
  const _Player({required this.label, required this.white});

  final String label;
  final bool white;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: white ? Colors.white : Colors.black,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white38),
        ),
      ),
      const SizedBox(width: 6),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 180),
        child: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
      ),
    ],
  );
}
