import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../domain/models/conversation_detail.dart';
import '../domain/models/conversation_summary.dart';

class ConversationRepository {
  final Dio _dio;

  ConversationRepository({Dio? dio}) : _dio = dio ?? ApiClient.instance;

  Future<ConversationSummary> createOrGetConversation({
    String? targetUserId,
    String? targetPhone,
  }) async {
    final payload = <String, dynamic>{};
    if (targetUserId != null) payload['target_user_id'] = targetUserId;
    if (targetPhone != null) payload['target_phone'] = targetPhone;

    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations',
      data: payload,
    );
    return ConversationSummary.fromJson(response.data!);
  }

  Future<List<ConversationSummary>> listConversations() async {
    final response = await _dio.get<List<dynamic>>('/api/v1/conversations');
    return (response.data ?? [])
        .map(
          (item) => ConversationSummary.fromJson(item as Map<String, dynamic>),
        )
        .toList();
  }

  Future<ConversationDetail> getConversation(String conversationId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId',
    );
    return ConversationDetail.fromJson(response.data!);
  }

  /// Clear this user's copy of the conversation history.
  ///
  /// The backend keeps the shared message rows so the other participant's
  /// copy is untouched; the clear is recorded per participant.
  Future<void> clearConversation(String conversationId) async {
    await _dio.post<dynamic>('/api/v1/conversations/$conversationId/clear');
  }

  Future<void> deleteConversation(String conversationId) async {
    await _dio.delete<dynamic>('/api/v1/conversations/$conversationId');
  }
}
