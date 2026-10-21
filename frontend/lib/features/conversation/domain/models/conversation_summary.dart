import 'conversation_participant_summary.dart';

/// Preview of the most recent message in a conversation.
class LastMessagePreview {
  final String id;
  final String senderId;
  final String body;
  final String status;
  final DateTime createdAt;
  final bool isDeleted;

  const LastMessagePreview({
    required this.id,
    required this.senderId,
    required this.body,
    required this.status,
    required this.createdAt,
    this.isDeleted = false,
  });

  factory LastMessagePreview.fromJson(Map<String, dynamic> json) {
    return LastMessagePreview(
      id: json['id'] as String,
      senderId: json['sender_id'] as String,
      body: json['body'] as String? ?? '',
      status: json['status'] as String? ?? 'sent',
      createdAt: DateTime.parse(json['created_at'] as String),
      isDeleted: json['is_deleted'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'sender_id': senderId,
      'body': body,
      'status': status,
      'created_at': createdAt.toIso8601String(),
      'is_deleted': isDeleted,
    };
  }
}

class ConversationSummary {
  final String id;
  final ConversationParticipantSummary participant;
  final int unreadCount;
  final bool isPinned;
  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime lastActivityAt;
  final LastMessagePreview? lastMessage;

  const ConversationSummary({
    required this.id,
    required this.participant,
    this.unreadCount = 0,
    this.isPinned = false,
    this.isArchived = false,
    required this.createdAt,
    required this.updatedAt,
    required this.lastActivityAt,
    this.lastMessage,
  });

  factory ConversationSummary.fromJson(Map<String, dynamic> json) {
    final rawLast = json['last_message'];
    return ConversationSummary(
      id: json['id'] as String,
      participant: ConversationParticipantSummary.fromJson(
        json['participant'] as Map<String, dynamic>,
      ),
      unreadCount: json['unread_count'] as int? ?? 0,
      isPinned: json['is_pinned'] as bool? ?? false,
      isArchived: json['is_archived'] as bool? ?? false,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      lastActivityAt: DateTime.parse(json['last_activity_at'] as String),
      lastMessage: rawLast is Map<String, dynamic>
          ? LastMessagePreview.fromJson(rawLast)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'participant': participant.toJson(),
      'unread_count': unreadCount,
      'is_pinned': isPinned,
      'is_archived': isArchived,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'last_activity_at': lastActivityAt.toIso8601String(),
      'last_message': lastMessage?.toJson(),
    };
  }

  ConversationSummary copyWith({
    String? id,
    ConversationParticipantSummary? participant,
    int? unreadCount,
    bool? isPinned,
    bool? isArchived,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastActivityAt,
    LastMessagePreview? lastMessage,
    bool clearLastMessage = false,
  }) {
    return ConversationSummary(
      id: id ?? this.id,
      participant: participant ?? this.participant,
      unreadCount: unreadCount ?? this.unreadCount,
      isPinned: isPinned ?? this.isPinned,
      isArchived: isArchived ?? this.isArchived,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastActivityAt: lastActivityAt ?? this.lastActivityAt,
      lastMessage: clearLastMessage ? null : (lastMessage ?? this.lastMessage),
    );
  }
}
