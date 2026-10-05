import 'conversation_participant_summary.dart';

class ConversationDetail {
  final String id;
  final List<ConversationParticipantSummary> participants;
  final int unreadCount;
  final bool isPinned;
  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime lastActivityAt;

  const ConversationDetail({
    required this.id,
    required this.participants,
    this.unreadCount = 0,
    this.isPinned = false,
    this.isArchived = false,
    required this.createdAt,
    required this.updatedAt,
    required this.lastActivityAt,
  });

  factory ConversationDetail.fromJson(Map<String, dynamic> json) {
    return ConversationDetail(
      id: json['id'] as String,
      participants:
          (json['participants'] as List<dynamic>?)
              ?.map(
                (e) => ConversationParticipantSummary.fromJson(
                  e as Map<String, dynamic>,
                ),
              )
              .toList() ??
          [],
      unreadCount: json['unread_count'] as int? ?? 0,
      isPinned: json['is_pinned'] as bool? ?? false,
      isArchived: json['is_archived'] as bool? ?? false,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      lastActivityAt: DateTime.parse(json['last_activity_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'participants': participants.map((p) => p.toJson()).toList(),
      'unread_count': unreadCount,
      'is_pinned': isPinned,
      'is_archived': isArchived,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'last_activity_at': lastActivityAt.toIso8601String(),
    };
  }
}
