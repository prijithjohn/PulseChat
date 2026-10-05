import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../domain/models/message_model.dart';

/// Data-layer repository for all message REST operations.
///
/// Mirrors the backend `/api/v1/conversations/{id}/messages` endpoints.
class MessageRepository {
  final Dio _dio;

  MessageRepository({Dio? dio}) : _dio = dio ?? ApiClient.instance;

  /// Send a message. Returns the server-canonical [MessageModel].
  Future<MessageModel> sendMessage({
    required String conversationId,
    required String clientMessageId,
    required String body,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId/messages',
      data: {
        'client_message_id': clientMessageId,
        'body': body,
      },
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

  /// Mark all messages in conversation as read up to [sequence].
  Future<void> markRead({
    required String conversationId,
    int? sequence,
  }) async {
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
}
