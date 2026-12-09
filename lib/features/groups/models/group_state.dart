import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../core/ui/decoded_images.dart';

class GroupState {
  GroupState({
    required this.id,
    required this.name,
    required this.creator,
    required Iterable<String> members,
    required Iterable<String> admins,
    required this.version,
    this.onlyAdminsSend = false,
    this.ended = false,
    this.photo = '',
    this.signer = '',
    this.signerDevice = '',
    this.signature = '',
  }) : members = List.unmodifiable(_normalize(members)),
       admins = List.unmodifiable(_normalize(admins));

  static const maxMembers = 256;
  static const maxNameLength = 60;
  static const maxPhotoLength = 96 << 10;
  static const prefix = 'grp_';
  static final _idPattern = RegExp(r'^grp_[0-9a-f]{24}$');

  final String id;
  final String name;
  final String creator;
  final List<String> members;
  final List<String> admins;
  final int version;
  final bool onlyAdminsSend;
  final bool ended;
  final String photo;
  final String signer;
  final String signerDevice;
  final String signature;

  static bool isGroupId(String id) => _idPattern.hasMatch(id);

  static List<String> _normalize(Iterable<String> ids) => ids.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet().toList()..sort();

  static String cleanName(String value) {
    final clean = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length > maxNameLength ? clean.substring(0, maxNameLength).trim() : clean;
  }

  bool isMember(String userId) => members.contains(userId);

  bool isAdmin(String userId) => admins.contains(userId);

  bool canSend(String userId) => !ended && isMember(userId) && (!onlyAdminsSend || isAdmin(userId));

  Uint8List? get photoBytes => DecodedImages.of(photo);

  List<int> signedBytes() => utf8.encode(
    jsonEncode([
      'nullpeer-group-v1',
      id,
      version,
      name,
      members,
      admins,
      creator,
      onlyAdminsSend ? 1 : 0,
      ended ? 1 : 0,
      photo.isEmpty ? '' : sha256.convert(utf8.encode(photo)).toString(),
      signer,
      signerDevice,
    ]),
  );

  GroupState next({String? name, Iterable<String>? members, Iterable<String>? admins, bool? onlyAdminsSend, bool? ended, String? photo}) => GroupState(
    id: id,
    name: name ?? this.name,
    creator: creator,
    members: members ?? this.members,
    admins: admins ?? this.admins,
    version: version + 1,
    onlyAdminsSend: onlyAdminsSend ?? this.onlyAdminsSend,
    ended: ended ?? this.ended,
    photo: photo ?? this.photo,
  );

  GroupState signedBy(String user, String device, String value) => GroupState(
    id: id,
    name: name,
    creator: creator,
    members: members,
    admins: admins,
    version: version,
    onlyAdminsSend: onlyAdminsSend,
    ended: ended,
    photo: photo,
    signer: user,
    signerDevice: device,
    signature: value,
  );

  GroupState unsigned(String user, String device) => signedBy(user, device, '');

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'creator': creator,
    'members': members,
    'admins': admins,
    'version': version,
    if (onlyAdminsSend) 'only_admins_send': true,
    if (ended) 'ended': true,
    if (photo.isNotEmpty) 'photo': photo,
    'signer': signer,
    'signer_device': signerDevice,
    'signature': signature,
  };

  static GroupState? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final creator = json['creator'];
    final members = json['members'];
    final admins = json['admins'];
    final version = json['version'];
    final photo = json['photo'] ?? '';
    final signer = json['signer'];
    final signerDevice = json['signer_device'];
    final signature = json['signature'];
    if (id is! String || !isGroupId(id) || name is! String || creator is! String) return null;
    if (members is! List || admins is! List || version is! int || version < 1) return null;
    if (photo is! String || photo.length > maxPhotoLength || signer is! String || signerDevice is! String || signature is! String) return null;
    if (members.length > maxMembers || admins.length > maxMembers) return null;
    final clean = cleanName(name);
    if (clean.isEmpty) return null;
    return GroupState(
      id: id,
      name: clean,
      creator: creator,
      members: members.whereType<String>().where((member) => member.length <= 64),
      admins: admins.whereType<String>().where((admin) => admin.length <= 64),
      version: version,
      onlyAdminsSend: json['only_admins_send'] == true,
      ended: json['ended'] == true,
      photo: photo,
      signer: signer,
      signerDevice: signerDevice,
      signature: signature,
    );
  }

  static String? rejection({required GroupState? current, required GroupState next, required bool signatureValid}) {
    if (!signatureValid) return 'signature';
    if (next.admins.isEmpty) return 'no_admin';
    if (next.members.length > maxMembers) return 'too_many_members';
    if (next.admins.any((admin) => !next.members.contains(admin)) && !next.ended) return 'admin_not_member';
    if (current == null) {
      if (next.version == 1 && (next.signer != next.creator || !next.isAdmin(next.creator) || !next.isMember(next.creator))) return 'not_creator';
      if (!next.isAdmin(next.signer)) return 'not_admin';
      return null;
    }
    if (next.id != current.id) return 'other_group';
    if (next.creator != current.creator) return 'creator_changed';
    if (current.ended) return 'ended';
    if (next.version <= current.version) return 'old_version';
    if (!current.isAdmin(next.signer)) return 'not_admin';
    if (next.signer != current.creator) {
      if (current.isMember(current.creator) && !next.isMember(current.creator)) return 'creator_removed';
      if (current.isAdmin(current.creator) && !next.isAdmin(current.creator)) return 'creator_demoted';
    }
    return null;
  }
}
