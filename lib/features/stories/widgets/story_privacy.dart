import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../chat/providers/chat_providers.dart';
import '../models/story.dart';
import '../providers/story_providers.dart';
import '../services/story_service.dart';

String privacyLabel(StoryPrivacy privacy) => switch (privacy.audience) {
  StoryAudience.friends => tx(en: 'All friends', pt: 'Todos os amigos', es: 'Todos los amigos'),
  StoryAudience.only => tx(en: 'Only ${privacy.people.length}', pt: 'Só ${privacy.people.length}', es: 'Solo ${privacy.people.length}'),
  StoryAudience.except => tx(en: 'Except ${privacy.people.length}', pt: 'Exceto ${privacy.people.length}', es: 'Excepto ${privacy.people.length}'),
};

Future<void> showStoryPrivacy(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: AppColors.surfaceElevated,
  isScrollControlled: true,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
  builder: (_) => const StoryPrivacySheet(),
);

class StoryPrivacySheet extends ConsumerStatefulWidget {
  const StoryPrivacySheet({super.key});

  @override
  ConsumerState<StoryPrivacySheet> createState() => _StoryPrivacySheetState();
}

class _StoryPrivacySheetState extends ConsumerState<StoryPrivacySheet> {
  late StoryPrivacy _privacy = ref.read(storyControllerProvider).privacy;

  void _save(StoryPrivacy privacy) {
    setState(() => _privacy = privacy);
    ref.read(storyControllerProvider.notifier).setPrivacy(privacy);
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider);
    final picking = _privacy.audience != StoryAudience.friends;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: picking ? 0.8 : 0.45,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text(
            tx(en: 'Who can see my stories', pt: 'Quem pode ver meus stories', es: 'Quién puede ver mis historias'),
            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            tx(
              en: 'Applies to the next stories you publish. Stories travel directly between devices and disappear after 24 hours.',
              pt: 'Vale para os próximos stories que você publicar. Os stories vão direto entre os aparelhos e somem depois de 24 horas.',
              es: 'Se aplica a las próximas historias que publiques. Las historias viajan directo entre dispositivos y desaparecen a las 24 horas.',
            ),
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          RadioGroup<StoryAudience>(
            groupValue: _privacy.audience,
            onChanged: (value) => _save(StoryPrivacy(audience: value ?? StoryAudience.friends, people: _privacy.people)),
            child: Column(
              children: [
                for (final (audience, label) in [
                  (StoryAudience.friends, tx(en: 'All my friends', pt: 'Todos os meus amigos', es: 'Todos mis amigos')),
                  (StoryAudience.except, tx(en: 'My friends except...', pt: 'Meus amigos, exceto...', es: 'Mis amigos excepto...')),
                  (StoryAudience.only, tx(en: 'Only share with...', pt: 'Compartilhar só com...', es: 'Compartir solo con...')),
                ])
                  RadioListTile<StoryAudience>(
                    key: ValueKey('story_privacy_${audience.name}'),
                    value: audience,
                    contentPadding: EdgeInsets.zero,
                    activeColor: AppColors.neonCyan,
                    title: Text(label, style: const TextStyle(color: Colors.white)),
                  ),
              ],
            ),
          ),
          if (picking) ...[
            const Divider(color: AppColors.border),
            for (final contact in contacts)
              CheckboxListTile(
                key: ValueKey('story_person_${contact.id}'),
                value: _privacy.people.contains(contact.id),
                contentPadding: EdgeInsets.zero,
                activeColor: _privacy.audience == StoryAudience.except ? AppColors.neonRed : AppColors.neonCyan,
                secondary: AppAvatar(photo: contact.photo, name: contact.name, radius: 16),
                title: Text(contact.name, style: const TextStyle(color: Colors.white)),
                onChanged: (checked) {
                  final people = {..._privacy.people};
                  if (checked ?? false) {
                    people.add(contact.id);
                  } else {
                    people.remove(contact.id);
                  }
                  _save(StoryPrivacy(audience: _privacy.audience, people: people));
                },
              ),
          ],
        ],
      ),
    );
  }
}
