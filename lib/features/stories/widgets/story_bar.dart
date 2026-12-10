import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/ui/app_avatar.dart';
import '../../auth/providers/auth_providers.dart';
import '../../groups/widgets/group_member.dart';
import '../../home/widgets/account_menus.dart';
import '../providers/story_providers.dart';
import 'story_composer.dart';
import 'story_viewer.dart';

class StatusTile extends ConsumerWidget {
  const StatusTile({super.key, required this.expanded, required this.onToggle});

  final bool expanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(storyControllerProvider);
    final unseen = state.others.keys.where(state.unseen).length;
    final total = state.others.length;
    final mine = state.mine.length;
    final any = total > 0 || mine > 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: expanded ? AppColors.serverBackground : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: expanded ? BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.3), width: 0.8) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const ValueKey('stories_toggle'),
          dense: true,
          onTap: onToggle,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              shape: BoxShape.circle,
              border: Border.all(
                color: unseen > 0
                    ? AppColors.neonCyan
                    : any
                    ? AppColors.neonCyan.withValues(alpha: 0.5)
                    : AppColors.border,
                width: unseen > 0 ? 1.5 : (any ? 1.2 : 1),
              ),
            ),
            child: Icon(
              Icons.donut_large_rounded,
              color: unseen > 0
                  ? AppColors.neonCyan
                  : any
                  ? AppColors.ink(0.7)
                  : AppColors.textMuted,
              size: 18,
            ),
          ),
          title: Text(
            tx(en: 'Status', pt: 'Status', es: 'Estado'),
            style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (unseen > 0)
                Container(
                  key: const ValueKey('stories_unseen'),
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [AppColors.neonCyan, AppColors.cyanSecondary]),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    unseen == 1 ? tx(en: '1 new', pt: '1 novo', es: '1 nuevo') : tx(en: '$unseen new', pt: '$unseen novos', es: '$unseen nuevos'),
                    style: const TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                )
              else if (any)
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.ink(0.24), width: 0.8),
                  ),
                  child: Text(
                    total > 0
                        ? (total == 1 ? tx(en: '1 seen', pt: '1 visto', es: '1 visto') : tx(en: '$total seen', pt: '$total vistos', es: '$total vistos'))
                        : (mine == 1 ? tx(en: '1 active', pt: '1 ativo', es: '1 activo') : tx(en: '$mine active', pt: '$mine ativos', es: '$mine activos')),
                    style: TextStyle(color: AppColors.ink(0.7), fontSize: 10, fontWeight: FontWeight.w500),
                  ),
                ),
              Icon(expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, color: AppColors.textSecondary, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class StoryBar extends ConsumerWidget {
  const StoryBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(storyControllerProvider);
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId)) ?? '';
    final own = ref.watch(ownIdentityProvider);
    final authors = state.authors;
    final hasMine = state.mine.isNotEmpty;
    return Container(
      key: const ValueKey('story_bar'),
      height: 86,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.sidePanel,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 0.5)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          GestureDetector(
            key: const ValueKey('story_mine'),
            onTap: () => hasMine ? showStoryViewer(context, authors: [userId], start: userId) : showStoryComposer(context),
            child: Container(
              margin: const EdgeInsets.only(right: 6),
              width: 60,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        padding: EdgeInsets.all(hasMine ? 2 : 0),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: hasMine ? AppColors.neonCyan : Colors.transparent, width: hasMine ? 2 : 0),
                        ),
                        child: AppAvatar(photo: own.profile.photoBytes, name: own.name, radius: 21),
                      ),
                      Positioned(
                        bottom: -1,
                        right: -1,
                        child: Semantics(
                          button: true,
                          label: tx(en: 'Add', pt: 'Adicionar', es: 'Añadir'),
                          child: GestureDetector(
                            key: const ValueKey('story_add'),
                            onTap: () => showStoryComposer(context),
                            child: Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                color: AppColors.neonCyan,
                                shape: BoxShape.circle,
                                border: Border.all(color: AppColors.sidePanel, width: 2),
                              ),
                              child: const Icon(Icons.add, color: Colors.black, size: 12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    hasMine ? tx(en: 'My status', pt: 'Meu Status', es: 'Mi estado') : tx(en: 'Create story', pt: 'Criar Story', es: 'Crear historia'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.ink(0.7), fontSize: 10, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
          if (authors.isNotEmpty) Container(margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 12), width: 1, color: AppColors.border),
          for (final author in authors) _FriendBubble(author: author, unseen: state.unseen(author), authors: authors),
        ],
      ),
    );
  }
}

class _FriendBubble extends ConsumerWidget {
  const _FriendBubble({required this.author, required this.unseen, required this.authors});

  final String author;
  final bool unseen;
  final List<String> authors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final member = ref.watch(groupMemberProvider(author));
    return GestureDetector(
      key: ValueKey('story_$author'),
      onTap: () => showStoryViewer(context, authors: authors, start: author),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 5),
        width: 60,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 46,
              height: 46,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: unseen
                    ? LinearGradient(colors: [AppColors.neonCyan, AppColors.cyanSecondary], begin: Alignment.topLeft, end: Alignment.bottomRight)
                    : null,
                border: unseen ? null : Border.all(color: AppColors.neonCyan.withValues(alpha: 0.45), width: 1.5),
              ),
              child: Container(
                padding: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.sidePanel),
                child: AppAvatar(photo: member.photo, name: member.name, radius: 19),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              member.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: unseen ? AppColors.textPrimary : AppColors.ink(0.7),
                fontSize: 10,
                fontWeight: unseen ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
