class BlockStatus {
  final bool isBlocked;
  final bool blockedByMe;
  final bool blockedByThem;

  const BlockStatus({
    required this.isBlocked,
    required this.blockedByMe,
    required this.blockedByThem,
  });

  factory BlockStatus.fromJson(Map<String, dynamic> json) {
    return BlockStatus(
      isBlocked: json['is_blocked'] as bool? ?? false,
      blockedByMe: json['blocked_by_me'] as bool? ?? false,
      blockedByThem: json['blocked_by_them'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'is_blocked': isBlocked,
      'blocked_by_me': blockedByMe,
      'blocked_by_them': blockedByThem,
    };
  }
}
