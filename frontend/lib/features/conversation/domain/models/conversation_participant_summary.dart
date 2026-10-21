class ConversationParticipantSummary {
  final String id;
  final String name;
  final String phone;
  final String? bio;
  final String? avatarUrl;
  final bool isActive;
  final bool isBlocked;
  final bool isOnline;
  final bool inCall;

  const ConversationParticipantSummary({
    required this.id,
    required this.name,
    required this.phone,
    this.bio,
    this.avatarUrl,
    this.isActive = true,
    this.isBlocked = false,
    this.isOnline = false,
    this.inCall = false,
  });

  factory ConversationParticipantSummary.fromJson(Map<String, dynamic> json) {
    return ConversationParticipantSummary(
      id: json['id'] as String,
      name: json['name'] as String,
      phone: json['phone'] as String,
      bio: json['bio'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      isActive: json['is_active'] as bool? ?? true,
      isBlocked: json['is_blocked'] as bool? ?? false,
      isOnline: json['is_online'] as bool? ?? false,
      inCall: json['in_call'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'bio': bio,
      'avatar_url': avatarUrl,
      'is_active': isActive,
      'is_blocked': isBlocked,
      'is_online': isOnline,
      'in_call': inCall,
    };
  }

  ConversationParticipantSummary copyWith({
    String? id,
    String? name,
    String? phone,
    String? bio,
    String? avatarUrl,
    bool? isActive,
    bool? isBlocked,
    bool? isOnline,
    bool? inCall,
  }) {
    return ConversationParticipantSummary(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      bio: bio ?? this.bio,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      isActive: isActive ?? this.isActive,
      isBlocked: isBlocked ?? this.isBlocked,
      isOnline: isOnline ?? this.isOnline,
      inCall: inCall ?? this.inCall,
    );
  }
}
