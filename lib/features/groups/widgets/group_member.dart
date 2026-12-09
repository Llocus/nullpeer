import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/providers/chat_providers.dart';
import '../../profile/profile_providers.dart';

class GroupMember {
  const GroupMember({required this.id, required this.name, this.photo, this.friend = false, this.self = false});

  final String id;
  final String name;
  final Uint8List? photo;
  final bool friend;
  final bool self;
}

final groupMemberProvider = Provider.family<GroupMember, String>((ref, id) {
  final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
  if (id == userId) {
    final own = ref.watch(ownProfileProvider);
    return GroupMember(
      id: id,
      name: tx(en: 'You', pt: 'Você', es: 'Tú'),
      photo: own.photoBytes,
      self: true,
    );
  }
  final contact = ref.watch(contactProvider(id));
  if (contact != null) return GroupMember(id: id, name: contact.name, photo: contact.photo, friend: true);
  final profile = ref.watch(chatControllerProvider.select((chat) => chat.profiles[id]));
  final handle = ref.watch(chatControllerProvider.select((chat) => chat.handles[id]));
  final name = profile?.displayName.trim() ?? '';
  return GroupMember(
    id: id,
    name: name.isNotEmpty ? name : handle ?? tx(en: 'Group member', pt: 'Membro do grupo', es: 'Miembro del grupo'),
    photo: profile?.photoBytes,
  );
});
