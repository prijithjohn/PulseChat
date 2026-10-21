/// A contact favourited by the authenticated user.
///
/// This is a directional relationship owned by the current account. The
/// persisted row is exposed as [favouriteUserId]; the target's own favourites
/// are independent.
class FavouriteContact {
  final String id;
  final String favouriteUserId;
  final String name;
  final String phone;
  final String? bio;
  final String? avatarUrl;
  final bool isActive;
  final bool isBlocked;
  final DateTime createdAt;

  const FavouriteContact({
    required this.id,
    required this.favouriteUserId,
    required this.name,
    required this.phone,
    this.bio,
    this.avatarUrl,
    this.isActive = true,
    this.isBlocked = false,
    required this.createdAt,
  });

  factory FavouriteContact.fromJson(Map<String, dynamic> json) {
    return FavouriteContact(
      id: json['id'] as String,
      favouriteUserId: json['favourite_user_id'] as String,
      name: json['name'] as String,
      phone: json['phone'] as String,
      bio: json['bio'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      isActive: json['is_active'] as bool? ?? true,
      isBlocked: json['is_blocked'] as bool? ?? false,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'favourite_user_id': favouriteUserId,
      'name': name,
      'phone': phone,
      'bio': bio,
      'avatar_url': avatarUrl,
      'is_active': isActive,
      'is_blocked': isBlocked,
      'created_at': createdAt.toIso8601String(),
    };
  }

  FavouriteContact copyWith({
    String? name,
    String? phone,
    String? bio,
    String? avatarUrl,
    bool? isActive,
    bool? isBlocked,
  }) {
    return FavouriteContact(
      id: id,
      favouriteUserId: favouriteUserId,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      bio: bio ?? this.bio,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      isActive: isActive ?? this.isActive,
      isBlocked: isBlocked ?? this.isBlocked,
      createdAt: createdAt,
    );
  }
}
