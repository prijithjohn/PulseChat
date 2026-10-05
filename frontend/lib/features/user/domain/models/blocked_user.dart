class BlockedUser {
  final String id;
  final String blockedUserId;
  final String name;
  final String phone;
  final DateTime createdAt;

  const BlockedUser({
    required this.id,
    required this.blockedUserId,
    required this.name,
    required this.phone,
    required this.createdAt,
  });

  factory BlockedUser.fromJson(Map<String, dynamic> json) {
    return BlockedUser(
      id: json['id'] as String,
      blockedUserId: json['blocked_user_id'] as String,
      name: json['name'] as String,
      phone: json['phone'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'blocked_user_id': blockedUserId,
      'name': name,
      'phone': phone,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
