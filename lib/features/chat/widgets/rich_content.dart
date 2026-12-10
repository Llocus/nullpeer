import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../../core/ui/header_actions.dart';
import '../../home/home_navigation.dart';
import '../providers/live_location.dart';
import '../models/message_content.dart';
import '../providers/chat_providers.dart';
import '../../activities/widgets/activity_card.dart';
import '../providers/friends_providers.dart';
import '../../servers/protocol/invite_link.dart';
import '../screens/location_map_screen.dart' show LocationMapScreen;
import '../../servers/providers/servers_providers.dart';

const pollColor = Color(0xFFFFB300);
const locationColor = Color(0xFF00E676);

InputDecoration _outlined({String? label, String? hint, Widget? prefix, Color? focus}) => InputDecoration(
  labelText: label,
  hintText: hint,
  labelStyle: TextStyle(color: AppColors.ink(0.6)),
  hintStyle: TextStyle(color: AppColors.ink(0.38), fontSize: 13),
  prefixIcon: prefix,
  isDense: true,
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: AppColors.ink(0.12)),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: focus ?? AppColors.neonCyan),
  ),
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
);

Widget _dialogHeader(BuildContext context, IconData icon, Color color, String title) => Container(
  constraints: const BoxConstraints(minHeight: 54),
  padding: const EdgeInsets.symmetric(horizontal: 16),
  color: AppColors.surface,
  child: Row(
    children: [
      Icon(icon, color: color, size: 22),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          title,
          style: TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
      IconButton(
        tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
        icon: Icon(Icons.close_rounded, color: AppColors.ink(0.7)),
        onPressed: () => Navigator.pop(context),
      ),
    ],
  ),
);

Future<PollContent?> showCreatePoll(BuildContext context) => showDialog<PollContent>(context: context, builder: (_) => const _CreatePollDialog());

class _CreatePollDialog extends StatefulWidget {
  const _CreatePollDialog();

  @override
  State<_CreatePollDialog> createState() => _CreatePollDialogState();
}

class _CreatePollDialogState extends State<_CreatePollDialog> {
  final _question = TextEditingController();
  final List<TextEditingController> _options = [TextEditingController(), TextEditingController()];
  bool _multiple = false;
  String? _error;

  @override
  void dispose() {
    _question.dispose();
    for (final option in _options) {
      option.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final question = _question.text.trim();
    final options = [
      for (final option in _options)
        if (option.text.trim().isNotEmpty) option.text.trim(),
    ];
    if (question.isEmpty) {
      setState(() => _error = tx(en: 'Write the question', pt: 'Escreva a pergunta', es: 'Escribe la pregunta'));
      return;
    }
    if (options.length < 2) {
      setState(
        () => _error = tx(en: 'Add at least 2 answer options', pt: 'Adicione pelo menos 2 opções de resposta', es: 'Añade al menos 2 opciones de respuesta'),
      );
      return;
    }
    Navigator.pop(context, PollContent(question: question, options: options, multiple: _multiple));
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dialogHeader(context, Icons.poll_rounded, pollColor, tx(en: 'Create poll', pt: 'Criar Enquete', es: 'Crear encuesta')),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const ValueKey('poll_question'),
                      controller: _question,
                      maxLength: PollContent.maxQuestionLength,
                      style: TextStyle(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.bold),
                      decoration: _outlined(
                        label: tx(en: 'Ask a question...', pt: 'Faça uma pergunta...', es: 'Haz una pregunta...'),
                        prefix: const Icon(Icons.help_outline_rounded, color: pollColor),
                        focus: pollColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tx(en: 'Answer options', pt: 'Opções de resposta', es: 'Opciones de respuesta'),
                      style: TextStyle(color: AppColors.ink(0.7), fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    for (final (index, option) in _options.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                key: ValueKey('poll_option_$index'),
                                controller: option,
                                maxLength: PollContent.maxOptionLength,
                                buildCounter: (_, {required currentLength, required isFocused, required maxLength}) => null,
                                style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
                                decoration: _outlined(
                                  hint: tx(en: 'Option ${index + 1}', pt: 'Opção ${index + 1}', es: 'Opción ${index + 1}'),
                                  prefix: Icon(Icons.radio_button_unchecked, size: 18, color: AppColors.ink(0.38)),
                                ),
                              ),
                            ),
                            if (_options.length > 2)
                              IconButton(
                                tooltip: tx(en: 'Remove option', pt: 'Remover opção', es: 'Quitar opción'),
                                icon: const Icon(Icons.remove_circle_outline, color: Colors.redAccent, size: 20),
                                onPressed: () => setState(() => _options.removeAt(index).dispose()),
                              ),
                          ],
                        ),
                      ),
                    if (_options.length < PollContent.maxOptions)
                      TextButton.icon(
                        key: const ValueKey('poll_add_option'),
                        style: TextButton.styleFrom(foregroundColor: pollColor, alignment: Alignment.centerLeft),
                        onPressed: () => setState(() => _options.add(TextEditingController())),
                        icon: const Icon(Icons.add, size: 18),
                        label: Text(
                          tx(en: 'Add option', pt: 'Adicionar opção', es: 'Añadir opción'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    Divider(color: AppColors.ink(0.1)),
                    SwitchListTile(
                      key: const ValueKey('poll_multiple'),
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: pollColor,
                      value: _multiple,
                      onChanged: (value) => setState(() => _multiple = value),
                      title: Text(
                        tx(en: 'Allow multiple answers', pt: 'Permitir várias respostas', es: 'Permitir varias respuestas'),
                        style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
                      ),
                    ),
                    if (_error != null) Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const ValueKey('poll_send'),
                      style: FilledButton.styleFrom(backgroundColor: pollColor, foregroundColor: Colors.black, minimumSize: const Size.fromHeight(46)),
                      onPressed: _submit,
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: Text(
                        tx(en: 'Send poll', pt: 'Enviar enquete', es: 'Enviar encuesta'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<ContactContent?> showShareContact(BuildContext context, {required String excludeId}) => showDialog<ContactContent>(
  context: context,
  builder: (_) => _ShareContactDialog(excludeId: excludeId),
);

class _ShareContactDialog extends ConsumerStatefulWidget {
  const _ShareContactDialog({required this.excludeId});

  final String excludeId;

  @override
  ConsumerState<_ShareContactDialog> createState() => _ShareContactDialogState();
}

class _ShareContactDialogState extends ConsumerState<_ShareContactDialog> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider).where((contact) => contact.id != widget.excludeId && contact.matches(_query)).toList();
    return Dialog(
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dialogHeader(context, Icons.person_rounded, AppColors.neonCyan, tx(en: 'Share contact', pt: 'Compartilhar contato', es: 'Compartir contacto')),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: SearchBox(
                controller: _search,
                hint: tx(en: 'Search friend...', pt: 'Buscar amigo...', es: 'Buscar amigo...'),
                onChanged: (value) => setState(() => _query = value.trim()),
              ),
            ),
            Flexible(
              child: contacts.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        tx(en: 'No friends to share.', pt: 'Nenhum amigo para compartilhar.', es: 'No hay amigos para compartir.'),
                        style: TextStyle(color: AppColors.ink(0.38)),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: contacts.length,
                      itemBuilder: (context, index) {
                        final contact = contacts[index];
                        return ListTile(
                          key: ValueKey('share_contact_${contact.id}'),
                          leading: AppAvatar(photo: contact.photo, name: contact.name),
                          title: Text(
                            contact.name,
                            style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(contact.friend.displayName, style: TextStyle(color: AppColors.ink(0.38), fontSize: 12)),
                          onTap: () => Navigator.pop(context, ContactContent(userId: contact.id, handle: contact.friend.handle, name: contact.realName)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<LocationContent?> showShareLocation(BuildContext context, {bool allowLive = true}) => showDialog<LocationContent>(
  context: context,
  builder: (_) => _ShareLocationDialog(allowLive: allowLive),
);

class _ShareLocationDialog extends StatefulWidget {
  const _ShareLocationDialog({required this.allowLive});

  final bool allowLive;

  @override
  State<_ShareLocationDialog> createState() => _ShareLocationDialogState();
}

class _ShareLocationDialogState extends State<_ShareLocationDialog> {
  final _label = TextEditingController();
  final _latitude = TextEditingController();
  final _longitude = TextEditingController();
  bool _locating = false;
  bool _manual = false;
  bool _deniedForever = false;
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _latitude.dispose();
    _longitude.dispose();
    super.dispose();
  }

  String get _defaultLabel => tx(en: 'Current location', pt: 'Localização atual', es: 'Ubicación actual');

  Future<void> _useGps({Duration? live}) async {
    setState(() {
      _locating = true;
      _error = null;
      _deniedForever = false;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError(
          tx(
            en: 'Location is turned off on this device.',
            pt: 'A localização está desligada neste aparelho.',
            es: 'La ubicación está desactivada en este dispositivo.',
          ),
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.deniedForever) {
        _deniedForever = true;
        throw StateError(tx(en: 'Location permission was denied.', pt: 'A permissão de localização foi negada.', es: 'Se denegó el permiso de ubicación.'));
      }
      if (permission == LocationPermission.denied) {
        throw StateError(tx(en: 'Location permission was denied.', pt: 'A permissão de localização foi negada.', es: 'Se denegó el permiso de ubicación.'));
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      if (!mounted) return;
      final label = _label.text.trim();
      final now = DateTime.now().millisecondsSinceEpoch;
      Navigator.pop(
        context,
        LocationContent(
          latitude: position.latitude,
          longitude: position.longitude,
          label: label.isEmpty
              ? (live == null ? _defaultLabel : tx(en: 'Live location', pt: 'Localização em tempo real', es: 'Ubicación en tiempo real'))
              : label,
          accuracy: position.accuracy,
          liveUntil: live == null ? 0 : now + live.inMilliseconds,
          updatedAt: live == null ? 0 : now,
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _locating = false;
        _manual = true;
        _error = error is StateError
            ? '${error.message} ${tx(en: 'You can type the coordinates.', pt: 'Você pode digitar as coordenadas.', es: 'Puedes escribir las coordenadas.')}'
            : tx(
                en: 'Could not get your location. You can type the coordinates.',
                pt: 'Não foi possível obter sua localização. Você pode digitar as coordenadas.',
                es: 'No se pudo obtener tu ubicación. Puedes escribir las coordenadas.',
              );
      });
    }
  }

  void _sendManual() {
    final latitude = double.tryParse(_latitude.text.trim().replaceAll(',', '.'));
    final longitude = double.tryParse(_longitude.text.trim().replaceAll(',', '.'));
    if (latitude == null || longitude == null || latitude.abs() > 90 || longitude.abs() > 180) {
      setState(
        () => _error = tx(
          en: 'Enter a valid latitude (-90 to 90) and longitude (-180 to 180).',
          pt: 'Informe latitude (-90 a 90) e longitude (-180 a 180) válidas.',
          es: 'Introduce una latitud (-90 a 90) y una longitud (-180 a 180) válidas.',
        ),
      );
      return;
    }
    final label = _label.text.trim();
    Navigator.pop(
      context,
      LocationContent(
        latitude: latitude,
        longitude: longitude,
        label: label.isEmpty ? tx(en: 'Location', pt: 'Localização', es: 'Ubicación') : label,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final numeric = [FilteringTextInputFormatter.allow(RegExp(r'[-0-9.,]'))];
    return Dialog(
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dialogHeader(context, Icons.location_on_rounded, locationColor, tx(en: 'Location', pt: 'Localização', es: 'Ubicación')),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const ValueKey('location_label'),
                    controller: _label,
                    maxLength: LocationContent.maxLabelLength,
                    style: TextStyle(color: AppColors.textPrimary),
                    decoration: _outlined(
                      label: tx(en: 'Place name (optional)', pt: 'Nome do local (opcional)', es: 'Nombre del lugar (opcional)'),
                      focus: locationColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    key: const ValueKey('location_gps'),
                    style: FilledButton.styleFrom(backgroundColor: locationColor, foregroundColor: Colors.black, minimumSize: const Size.fromHeight(46)),
                    onPressed: _locating ? null : _useGps,
                    icon: _locating
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                        : const Icon(Icons.my_location_rounded, size: 18),
                    label: Text(tx(en: 'Send my current location', pt: 'Enviar minha localização atual', es: 'Enviar mi ubicación actual')),
                  ),
                  if (widget.allowLive) ...[
                    const SizedBox(height: 12),
                    Text(
                      tx(en: 'Live location for', pt: 'Localização em tempo real por', es: 'Ubicación en tiempo real durante'),
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (label, duration) in [
                          ('15 min', const Duration(minutes: 15)),
                          ('1 h', const Duration(hours: 1)),
                          ('8 h', LocationContent.maxLive),
                        ])
                          ActionChip(
                            key: ValueKey('location_live_${duration.inMinutes}'),
                            avatar: const Icon(Icons.share_location_rounded, size: 16, color: locationColor),
                            label: Text(label),
                            onPressed: _locating ? null : () => _useGps(live: duration),
                          ),
                      ],
                    ),
                  ],
                  if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12))],
                  if (_deniedForever)
                    TextButton(
                      onPressed: Geolocator.openAppSettings,
                      child: Text(tx(en: 'Open app settings', pt: 'Abrir configurações do app', es: 'Abrir ajustes de la app')),
                    ),
                  const SizedBox(height: 8),
                  if (!_manual)
                    TextButton(
                      key: const ValueKey('location_manual'),
                      onPressed: () => setState(() => _manual = true),
                      child: Text(tx(en: 'Type coordinates', pt: 'Digitar coordenadas', es: 'Escribir coordenadas')),
                    )
                  else ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('location_latitude'),
                            controller: _latitude,
                            inputFormatters: numeric,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                            style: TextStyle(color: AppColors.textPrimary),
                            decoration: _outlined(
                              label: tx(en: 'Latitude', pt: 'Latitude', es: 'Latitud'),
                              focus: locationColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            key: const ValueKey('location_longitude'),
                            controller: _longitude,
                            inputFormatters: numeric,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                            style: TextStyle(color: AppColors.textPrimary),
                            decoration: _outlined(
                              label: tx(en: 'Longitude', pt: 'Longitude', es: 'Longitud'),
                              focus: locationColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      key: const ValueKey('location_send_manual'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: locationColor,
                        side: const BorderSide(color: locationColor),
                        minimumSize: const Size.fromHeight(44),
                      ),
                      onPressed: _sendManual,
                      child: Text(tx(en: 'Send location', pt: 'Enviar localização', es: 'Enviar ubicación')),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

BoxDecoration _cardDecoration(bool mine) => BoxDecoration(
  color: mine ? AppColors.neonCyan.withValues(alpha: 0.12) : AppColors.bubbleFriend,
  borderRadius: BorderRadius.only(
    topLeft: const Radius.circular(14),
    topRight: const Radius.circular(14),
    bottomLeft: Radius.circular(mine ? 14 : 0),
    bottomRight: Radius.circular(mine ? 0 : 14),
  ),
  border: Border.all(color: mine ? AppColors.neonCyan.withValues(alpha: 0.3) : AppColors.border),
);

class ContentView extends StatelessWidget {
  const ContentView({super.key, required this.messageId, required this.content, required this.mine, required this.userId, this.senderId = '', this.onVote});

  final String messageId;
  final String senderId;
  final MessageContent content;
  final bool mine;
  final String userId;
  final ValueChanged<List<int>>? onVote;

  @override
  Widget build(BuildContext context) => switch (content) {
    final PollContent poll => _PollCard(messageId: messageId, poll: poll, mine: mine, userId: userId, onVote: onVote),
    final ContactContent contact => _ContactCard(contact: contact, mine: mine, userId: userId),
    final LocationContent location => _LocationCard(messageId: messageId, location: location, mine: mine),
    StickerContent() || GifContent() => const SizedBox.shrink(),
    final ActivityContent activity => ActivityCard(content: activity, host: senderId, mine: mine),
    final ServerInviteContent invite => ServerInviteCard(invite: invite),
  };
}

class _PollCard extends StatelessWidget {
  const _PollCard({required this.messageId, required this.poll, required this.mine, required this.userId, this.onVote});

  final String messageId;
  final PollContent poll;
  final bool mine;
  final String userId;
  final ValueChanged<List<int>>? onVote;

  void _toggle(int index) {
    final current = [...?poll.votes[userId]];
    final next = current.contains(index) ? (current..remove(index)) : (poll.multiple ? [...current, index] : [index]);
    onVote?.call(next..sort());
  }

  @override
  Widget build(BuildContext context) {
    final total = poll.totalVotes;
    final mineChoices = poll.votes[userId] ?? const [];
    return Container(
      key: ValueKey('poll_$messageId'),
      constraints: const BoxConstraints(maxWidth: 300),
      padding: const EdgeInsets.all(12),
      decoration: _cardDecoration(mine),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.poll_rounded, color: Color(0xFFFFB74D), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  poll.question,
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            poll.multiple
                ? tx(en: 'Multiple choice', pt: 'Múltipla escolha', es: 'Opción múltiple')
                : tx(en: 'Single choice', pt: 'Escolha única', es: 'Opción única'),
            style: TextStyle(color: AppColors.ink(0.38), fontSize: 11),
          ),
          const SizedBox(height: 10),
          for (final (index, option) in poll.options.indexed)
            Builder(
              builder: (context) {
                final votes = poll.votesFor(index);
                final voted = mineChoices.contains(index);
                final percent = total > 0 ? votes / total : 0.0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    key: ValueKey('poll_${messageId}_option_$index'),
                    onTap: onVote == null ? null : () => _toggle(index),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: voted ? AppColors.neonCyan.withValues(alpha: 0.6) : AppColors.ink(0.1), width: voted ? 1.5 : 1),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: percent.clamp(0.0, 1.0),
                              child: Container(color: voted ? AppColors.neonCyan.withValues(alpha: 0.25) : AppColors.textPrimary.withValues(alpha: 0.08)),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            child: Row(
                              children: [
                                Icon(
                                  poll.multiple
                                      ? (voted ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded)
                                      : (voted ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
                                  size: 18,
                                  color: voted ? AppColors.neonCyan : AppColors.ink(0.38),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    option,
                                    style: TextStyle(color: AppColors.textPrimary, fontSize: 13, fontWeight: voted ? FontWeight.w600 : FontWeight.normal),
                                  ),
                                ),
                                if (total > 0) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    '$votes (${(percent * 100).toStringAsFixed(0)}%)',
                                    style: TextStyle(color: voted ? AppColors.neonCyan : AppColors.ink(0.54), fontSize: 11, fontWeight: FontWeight.w500),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          Text(switch (poll.voters) {
            0 => tx(en: 'No votes yet', pt: 'Nenhum voto ainda', es: 'Aún no hay votos'),
            1 => tx(en: '1 person voted', pt: '1 pessoa votou', es: '1 persona votó'),
            final count => tx(en: '$count people voted', pt: '$count pessoas votaram', es: '$count personas votaron'),
          }, style: TextStyle(color: AppColors.ink(0.38), fontSize: 11)),
        ],
      ),
    );
  }
}

class _ContactCard extends ConsumerWidget {
  const _ContactCard({required this.contact, required this.mine, required this.userId});

  final ContactContent contact;
  final bool mine;
  final String userId;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref.read(friendsProvider.notifier).request(contact.handle);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result.error != null
              ? txError(result.error!)
              : result.connected
              ? tx(en: 'You are now friends', pt: 'Vocês agora são amigos', es: 'Ahora son amigos')
              : tx(en: 'Friend request sent', pt: 'Pedido de amizade enviado', es: 'Solicitud de amistad enviada'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final friend = ref.watch(friendsProvider.select((state) => state.byId(contact.userId)));
    final self = contact.userId == userId;
    return Container(
      key: ValueKey('contact_card_${contact.userId}'),
      width: 280,
      padding: const EdgeInsets.all(12),
      decoration: _cardDecoration(mine),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              AppAvatar(name: contact.name, radius: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      contact.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      contact.handle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!self) ...[
            Divider(color: AppColors.ink(0.1), height: 20),
            if (friend?.accepted ?? false)
              TextButton.icon(
                key: ValueKey('contact_chat_${contact.userId}'),
                style: TextButton.styleFrom(foregroundColor: AppColors.neonCyan),
                onPressed: () => ref.read(chatNavigationProvider.notifier).open(contact.userId),
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: Text(tx(en: 'Message', pt: 'Conversar', es: 'Conversar')),
              )
            else if (friend != null)
              Center(
                child: Text(
                  tx(en: 'Request pending', pt: 'Pedido pendente', es: 'Solicitud pendiente'),
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
              )
            else
              TextButton.icon(
                key: ValueKey('contact_add_${contact.userId}'),
                style: TextButton.styleFrom(foregroundColor: AppColors.neonGreen),
                onPressed: () => _add(context, ref),
                icon: const Icon(Icons.person_add_alt_1, size: 18),
                label: Text(tx(en: 'Add friend', pt: 'Adicionar amigo', es: 'Agregar amigo')),
              ),
          ],
        ],
      ),
    );
  }
}

String _clock(int millis) {
  final time = DateTime.fromMillisecondsSinceEpoch(millis);
  return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
}

String liveLocationStatus(LocationContent location, DateTime now) => location.liveAt(now)
    ? tx(en: 'Live until ${_clock(location.liveUntil)}', pt: 'Ao vivo até ${_clock(location.liveUntil)}', es: 'En vivo hasta ${_clock(location.liveUntil)}')
    : tx(en: 'Live location ended', pt: 'Localização em tempo real encerrada', es: 'Ubicación en tiempo real terminada');

class _LocationCard extends ConsumerWidget {
  const _LocationCard({required this.messageId, required this.location, required this.mine});

  final String messageId;
  final LocationContent location;
  final bool mine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final live = location.liveAt(now);
    final sharingHere = mine && ref.watch(liveLocationProvider.select((ids) => ids.contains(messageId)));
    return InkWell(
      key: ValueKey('location_card_$messageId'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LocationMapScreen(location: location, messageId: messageId),
        ),
      ),
      child: Container(
        width: 280,
        padding: const EdgeInsets.all(12),
        decoration: _cardDecoration(mine),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(color: locationColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                  child: Icon(location.live ? Icons.share_location_rounded : Icons.location_on_rounded, color: locationColor, size: 28),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        location.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
                      ),
                      Text(location.coordinates, style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                      const SizedBox(height: 2),
                      if (location.live)
                        Row(
                          children: [
                            if (live)
                              Container(
                                width: 8,
                                height: 8,
                                margin: const EdgeInsets.only(right: 6),
                                decoration: const BoxDecoration(color: Colors.redAccent, shape: BoxShape.circle),
                              ),
                            Flexible(
                              child: Text(
                                liveLocationStatus(location, now),
                                key: ValueKey('location_live_status_$messageId'),
                                style: TextStyle(color: live ? locationColor : AppColors.textMuted, fontSize: 11),
                              ),
                            ),
                          ],
                        )
                      else
                        Text(
                          tx(en: 'Tap to open the map', pt: 'Toque para abrir o mapa', es: 'Toca para abrir el mapa'),
                          style: const TextStyle(color: locationColor, fontSize: 11),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (sharingHere && live)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  key: ValueKey('location_stop_$messageId'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent),
                  ),
                  onPressed: () {
                    final found = ref.read(liveMessageProvider(messageId));
                    if (found != null) unawaited(ref.read(liveLocationProvider.notifier).stop(found.peerId, messageId));
                  },
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: Text(tx(en: 'Stop sharing', pt: 'Parar de compartilhar', es: 'Dejar de compartir')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const mapTileUrl = String.fromEnvironment('MAP_TILE_URL', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
const mapTileAttribution = String.fromEnvironment('MAP_TILE_ATTRIBUTION', defaultValue: 'OpenStreetMap contributors');
const mapTileDarken = bool.fromEnvironment('MAP_TILE_DARKEN', defaultValue: true);

class MapTiles extends StatelessWidget {
  const MapTiles({super.key});

  static const _darken = ColorFilter.matrix([-0.85, 0, 0, 0, 230, 0, -0.85, 0, 0, 230, 0, 0, -0.85, 0, 230, 0, 0, 0, 1, 0]);

  @override
  Widget build(BuildContext context) => TileLayer(
    urlTemplate: mapTileUrl,
    userAgentPackageName: 'com.nullpeer.app',
    maxNativeZoom: 19,
    tileBuilder: mapTileDarken ? (context, tile, _) => ColorFiltered(colorFilter: _darken, child: tile) : null,
  );
}

class MapAttribution extends StatelessWidget {
  const MapAttribution({super.key});

  @override
  Widget build(BuildContext context) => const RichAttributionWidget(attributions: [TextSourceAttribution(mapTileAttribution)]);
}

class ServerInviteCard extends ConsumerStatefulWidget {
  const ServerInviteCard({super.key, required this.invite});

  final ServerInviteContent invite;

  @override
  ConsumerState<ServerInviteCard> createState() => _ServerInviteCardState();
}

class _ServerInviteCardState extends ConsumerState<ServerInviteCard> {
  bool _loading = false;
  String? _joined;

  Future<void> _join() async {
    final parsed = InviteLink.parse(widget.invite.inviteUrl);
    if (parsed == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tx(en: 'Invalid invite link.', pt: 'Link de convite inválido.', es: 'Enlace de invitación inválido.')),
          backgroundColor: AppColors.neonRed,
        ),
      );
      return;
    }
    setState(() => _loading = true);
    final (serverId, error) = await ref.read(serversControllerProvider.notifier).join(parsed);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (serverId != null) _joined = serverId;
    });
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error), backgroundColor: AppColors.neonRed));
    } else if (serverId != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tx(en: 'Joined server!', pt: 'Entrou no servidor!', es: '¡Te uniste al servidor!')),
          backgroundColor: AppColors.neonCyan,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final alreadyMember = ref.watch(serversControllerProvider.select((state) => state.servers.any((s) => s.id == widget.invite.serverId)));
    final isJoined = _joined != null || alreadyMember;

    return Container(
      width: 260,
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: AppColors.forId(widget.invite.serverId), borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: Text(
                  widget.invite.serverName.characters.take(2).toString().toUpperCase(),
                  style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tx(en: 'SERVER INVITE', pt: 'CONVITE PARA SERVIDOR', es: 'INVITACIÓN A SERVIDOR'),
                      style: TextStyle(color: AppColors.neonCyan, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.8),
                    ),
                    Text(
                      widget.invite.serverName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (widget.invite.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              widget.invite.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 36,
            child: isJoined
                ? OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.neonCyan,
                      side: BorderSide(color: AppColors.neonCyan),
                    ),
                    icon: const Icon(Icons.check_rounded, size: 16),
                    label: Text(tx(en: 'Joined', pt: 'Entrou', es: 'Unido')),
                    onPressed: null,
                  )
                : FilledButton(
                    key: ValueKey('join_server_${widget.invite.serverId}'),
                    style: FilledButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: Colors.black),
                    onPressed: _loading ? null : _join,
                    child: _loading
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                        : Text(
                            tx(en: 'Join Server', pt: 'Entrar no servidor', es: 'Unirse al servidor'),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}
