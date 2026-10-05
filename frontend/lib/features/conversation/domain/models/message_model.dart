/// Domain model for a single 1-to-1 chat message.
///
/// Fields match the backend [MessageResponse] Pydantic schema.
class MessageModel {
  final String id;
  final String conversationId;
  final String senderId;
  final String clientMessageId;
  final int sequence;
  final String body;
  final String status; // 'sent' | 'delivered' | 'read'
  final DateTime createdAt;
  final DateTime? deliveredAt;
  final DateTime? readAt;
  final bool isDeleted;
  final DateTime? deletedAt;

  const MessageModel({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.clientMessageId,
    required this.sequence,
    required this.body,
    required this.status,
    required this.createdAt,
    this.deliveredAt,
    this.readAt,
    this.isDeleted = false,
    this.deletedAt,
  });

  factory MessageModel.fromJson(Map<String, dynamic> json) {
    return MessageModel(
      id: json['id'] as String,
      conversationId: json['conversation_id'] as String,
      senderId: json['sender_id'] as String,
      clientMessageId: json['client_message_id'] as String,
      sequence: json['sequence'] as int,
      body: json['body'] as String,
      status: json['status'] as String? ?? 'sent',
      createdAt: DateTime.parse(json['created_at'] as String),
      deliveredAt: json['delivered_at'] != null
          ? DateTime.parse(json['delivered_at'] as String)
          : null,
      readAt: json['read_at'] != null
          ? DateTime.parse(json['read_at'] as String)
          : null,
      isDeleted: json['is_deleted'] as bool? ?? false,
      deletedAt: json['deleted_at'] != null
          ? DateTime.parse(json['deleted_at'] as String)
          : null,
    );
  }

  MessageModel copyWith({
    String? id,
    String? conversationId,
    String? senderId,
    String? clientMessageId,
    int? sequence,
    String? body,
    String? status,
    DateTime? createdAt,
    DateTime? deliveredAt,
    DateTime? readAt,
    bool? isDeleted,
    DateTime? deletedAt,
  }) {
    return MessageModel(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      senderId: senderId ?? this.senderId,
      clientMessageId: clientMessageId ?? this.clientMessageId,
      sequence: sequence ?? this.sequence,
      body: body ?? this.body,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      deliveredAt: deliveredAt ?? this.deliveredAt,
      readAt: readAt ?? this.readAt,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }
}
