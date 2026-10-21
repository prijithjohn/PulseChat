import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../domain/models/call_log_entry.dart';

/// Reads the authenticated user's persisted call history.
class CallRepository {
  final Dio _dio;

  CallRepository({Dio? dio}) : _dio = dio ?? ApiClient.instance;

  /// Fetches call history newest-first.
  Future<List<CallLogEntry>> listCallHistory({
    int limit = 50,
    int offset = 0,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/calls',
      queryParameters: {'limit': limit, 'offset': offset},
    );
    final data = response.data ?? const <String, dynamic>{};
    final items = data['items'] as List<dynamic>? ?? const [];
    return items
        .map((item) => CallLogEntry.fromJson(item as Map<String, dynamic>))
        .toList();
  }
}
