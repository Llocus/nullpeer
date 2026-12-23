import 'dart:typed_data';

import '../../profile/profile.dart';
import 'contact_settings.dart';
import 'friend.dart';
import 'presence.dart';

class Contact {
  const Contact({required this.friend, required this.profile, required this.presence, this.nickname = '', this.mute});

  final Friend friend;
  final Profile profile;
  final PresenceStatus presence;
  final String nickname;
  final Mute? mute;

  String get id => friend.id;

  String get realName => profile.displayName.trim().isNotEmpty ? profile.displayName.trim() : friend.displayName;

  String get name => nickname.isNotEmpty ? nickname : realName;

  bool get nicknamed => nickname.isNotEmpty;

  bool get messagesMuted => mute?.messages ?? false;

  bool get callsMuted => mute?.calls ?? false;

  String get note => profile.note.trim();

  Uint8List? get photo => profile.photoBytes;

  bool get online => presence.isReachable;

  String get statusLine => note.isNotEmpty ? note : presence.label;

  bool matches(String query) {
    if (query.isEmpty) return true;
    final lower = query.toLowerCase();
    return name.toLowerCase().contains(lower) ||
        realName.toLowerCase().contains(lower) ||
        friend.handle.toLowerCase().contains(lower) ||
        friend.uniqueName.toLowerCase().contains(lower) ||
        note.toLowerCase().contains(lower);
  }

  @override
  bool operator ==(Object other) =>
      other is Contact &&
      identical(other.friend, friend) &&
      identical(other.profile, profile) &&
      other.presence == presence &&
      other.nickname == nickname &&
      identical(other.mute, mute);

  @override
  int get hashCode => Object.hash(identityHashCode(friend), identityHashCode(profile), presence, nickname, identityHashCode(mute));
}
