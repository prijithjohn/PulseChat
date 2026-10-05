class UserSearchResult {
  final String id;
  final String name;
  final String phone;
  final String? bio;
  final bool isActive;
  final bool isBlocked;

  const UserSearchResult({
    required this.id,
    required this.name,
    required this.phone,
    this.bio,
    required this.isActive,
    this.isBlocked = false,
  });

  factory UserSearchResult.fromJson(Map<String, dynamic> json) {
    return UserSearchResult(
      id: json['id'] as String,
      name: json['name'] as String,
      phone: json['phone'] as String,
      bio: json['bio'] as String?,
      isActive: json['is_active'] as bool? ?? true,
      isBlocked: json['is_blocked'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'bio': bio,
      'is_active': isActive,
      'is_blocked': isBlocked,
    };
  }

  UserSearchResult copyWith({
    bool? isBlocked,
  }) {
    return UserSearchResult(
      id: id,
      name: name,
      phone: phone,
      bio: bio,
      isActive: isActive,
      isBlocked: isBlocked ?? this.isBlocked,
    );
  }
}
