class Friend {
  const Friend({
    required this.id,
    required this.handle,
    this.uniqueName = '',
    this.accepted = false,
    this.incoming = false,
    this.note = '',
    this.profileUpdatedAt = 0,
  });

  final String id;
  final String handle;
  final String uniqueName;
  final bool accepted;
  final bool incoming;
  final String note;
  final int profileUpdatedAt;

  bool get pending => !accepted;

  String get displayName => uniqueName.isEmpty ? handle : '@$uniqueName';

  factory Friend.fromJson(Map<String, dynamic> json) => Friend(
    id: json['id'] as String? ?? '',
    handle: json['handle'] as String? ?? '',
    uniqueName: json['unique_name'] as String? ?? '',
    accepted: json['status'] == 'accepted',
    incoming: json['direction'] == 'incoming',
    note: json['note'] as String? ?? '',
    profileUpdatedAt: (json['profile_updated_at'] as num?)?.toInt() ?? 0,
  );
}
