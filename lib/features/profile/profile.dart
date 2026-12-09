import 'dart:typed_data';

import '../../core/ui/decoded_images.dart';

class Profile {
  const Profile({this.displayName = '', this.note = '', this.photo = '', this.updatedAt = 0});

  final String displayName;
  final String note;
  final String photo;
  final int updatedAt;

  static const maxNameLength = 64;
  static const maxNoteLength = 140;
  static const maxPhotoLength = 400 << 10;

  Uint8List? get photoBytes => DecodedImages.of(photo);

  Profile copyWith({String? displayName, String? note, String? photo, int? updatedAt}) =>
      Profile(displayName: displayName ?? this.displayName, note: note ?? this.note, photo: photo ?? this.photo, updatedAt: updatedAt ?? this.updatedAt);

  Map<String, dynamic> toJson() => {'display_name': displayName, 'note': note, 'photo': photo, 'updated_at': updatedAt};

  static Profile? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['display_name'];
    final note = json['note'];
    final photo = json['photo'];
    final updatedAt = json['updated_at'];
    if (name is! String || note is! String || photo is! String || updatedAt is! num) return null;
    if (name.length > maxNameLength || note.length > maxNoteLength || photo.length > maxPhotoLength) return null;
    return Profile(displayName: name, note: note, photo: photo, updatedAt: updatedAt.toInt());
  }
}
