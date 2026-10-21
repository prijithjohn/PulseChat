import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/offline_database.dart';
import '../domain/models/message_model.dart';

/// Data-layer repository for all message REST operations.
///
/// Mirrors the backend `/api/v1/conversations/{id}/messages` endpoints.
class MessageRepository {
  final Dio _dio;
  final OfflineDatabase _offlineDb;

  MessageRepository({Dio? dio, OfflineDatabase? offlineDb})
    : _dio = dio ?? ApiClient.instance,
      _offlineDb = offlineDb ?? OfflineDatabase();

  /// Send a message. Returns the server-canonical [MessageModel].
  Future<MessageModel> sendMessage({
    required String conversationId,
    required String clientMessageId,
    required String body,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId/messages',
      data: {'client_message_id': clientMessageId, 'body': body},
    );
    return MessageModel.fromJson(response.data!);
  }

  /// Fetch messages for a conversation, newest-last (server sequence asc).
  ///
  /// Pass [beforeSequence] for older-page loading.
  Future<({List<MessageModel> items, bool hasMore, int? lastSequence})>
  listMessages({
    required String conversationId,
    int limit = 50,
    int? beforeSequence,
    int? afterSequence,
  }) async {
    final queryParams = <String, dynamic>{'limit': limit};
    if (beforeSequence != null) queryParams['before_sequence'] = beforeSequence;
    if (afterSequence != null) queryParams['after_sequence'] = afterSequence;

    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId/messages',
      queryParameters: queryParams,
    );

    final data = response.data!;
    final items = (data['items'] as List<dynamic>)
        .map((e) => MessageModel.fromJson(e as Map<String, dynamic>))
        .toList();

    return (
      items: items,
      hasMore: data['has_more'] as bool? ?? false,
      lastSequence: data['last_sequence'] as int?,
    );
  }

  /// Search this conversation's message bodies (case-insensitive substring).
  ///
  /// The backend scopes the query to this conversation and to the current
  /// user's clear-chat watermark.
  Future<({List<MessageModel> items, bool hasMore})> searchMessages({
    required String conversationId,
    required String query,
    int limit = 50,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId/messages/search',
      queryParameters: {'q': query, 'limit': limit},
    );
    final data = response.data!;
    final items = (data['items'] as List<dynamic>)
        .map((e) => MessageModel.fromJson(e as Map<String, dynamic>))
        .toList();
    return (items: items, hasMore: data['has_more'] as bool? ?? false);
  }

  /// Clear this user's copy of the chat on the server.
  Future<void> clearChat({required String conversationId}) async {
    await _dio.post<dynamic>('/api/v1/conversations/$conversationId/clear');
  }

  /// Remove this conversation's cached messages from the local database.
  Future<void> deleteCachedMessages(String conversationId) async {
    await _offlineDb.deleteCachedMessages(conversationId);
  }

  /// Remove unsent queued messages for a conversation that was cleared.
  Future<void> deletePendingOutgoingMessages(String conversationId) async {
    await _offlineDb.deletePendingOutgoingMessages(conversationId);
  }

  /// Mark all messages in conversation as read up to [sequence].
  Future<void> markRead({required String conversationId, int? sequence}) async {
    await _dio.post<dynamic>(
      '/api/v1/conversations/$conversationId/messages/read',
      data: {'sequence': sequence},
    );
  }

  /// Acknowledge delivery of a single message.
  Future<MessageModel> markDelivered({
    required String conversationId,
    required String messageId,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId/messages/$messageId/deliver',
    );
    return MessageModel.fromJson(response.data!);
  }

  /// Soft-delete a message owned by the current user.
  Future<void> deleteMessage({
    required String conversationId,
    required String messageId,
  }) async {
    await _dio.delete<dynamic>(
      '/api/v1/conversations/$conversationId/messages/$messageId',
    );
  }

  Future<void> enqueueOutgoingMessage({
    required String conversationId,
    required String clientMessageId,
    required String body,
    required String currentUserId,
  }) async {
    await _offlineDb.enqueueOutgoingMessage(
      conversationId: conversationId,
      senderId: currentUserId,
      clientMessageId: clientMessageId,
      body: body,
    );
  }

  Future<
    List<
      ({
        String conversationId,
        String clientMessageId,
        String body,
        String currentUserId,
        DateTime createdAt,
      })
    >
  >
  getPendingOutgoingMessages() async {
    final rows = await _offlineDb.fetchPendingOutgoingMessages();
    return rows
        .map(
          (row) => (
            conversationId: row['conversation_id'] as String,
            clientMessageId: row['client_message_id'] as String,
            body: row['body'] as String,
            currentUserId: row['sender_id'] as String,
            createdAt: DateTime.parse(row['created_at'] as String),
          ),
        )
        .toList();
  }

  Future<void> removePendingOutgoingMessage(String clientMessageId) async {
    await _offlineDb.removePendingOutgoingMessage(clientMessageId);
  }

  Future<void> cacheMessages({
    required String conversationId,
    required List<MessageModel> messages,
  }) async {
    for (final message in messages) {
      await _offlineDb.upsertCachedMessage({
        'id': message.id,
        'conversation_id': message.conversationId,
        'sender_id': message.senderId,
        'client_message_id': message.clientMessageId,
        'sequence': message.sequence,
        'body': message.body,
        'status': message.status,
        'created_at': message.createdAt.toUtc().toIso8601String(),
        'delivered_at': message.deliveredAt?.toUtc().toIso8601String(),
        'read_at': message.readAt?.toUtc().toIso8601String(),
        'is_deleted': message.isDeleted,
        'deleted_at': message.deletedAt?.toUtc().toIso8601String(),
      });
    }
  }

  Future<List<MessageModel>> loadCachedMessages(String conversationId) async {
    final rows = await _offlineDb.cachedMessagesForConversation(conversationId);
    return rows
        .map(
          (row) => MessageModel(
            id: row['id'] as String,
            conversationId: row['conversation_id'] as String,
            senderId: row['sender_id'] as String,
            clientMessageId: row['client_message_id'] as String,
            sequence: row['sequence'] as int,
            body: row['body'] as String,
            status: row['status'] as String? ?? 'sent',
            createdAt: DateTime.parse(row['created_at'] as String),
            deliveredAt: row['delivered_at'] != null
                ? DateTime.parse(row['delivered_at'] as String)
                : null,
            readAt: row['read_at'] != null
                ? DateTime.parse(row['read_at'] as String)
                : null,
            isDeleted: row['is_deleted'] as bool? ?? false,
            deletedAt: row['deleted_at'] != null
                ? DateTime.parse(row['deleted_at'] as String)
                : null,
          ),
        )
        .toList();
  }
}
