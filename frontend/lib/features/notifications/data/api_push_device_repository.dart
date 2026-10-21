import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../application/push_notification_coordinator.dart';

class ApiPushDeviceRepository implements PushDeviceRepository {
  ApiPushDeviceRepository({Dio? dio}) : _dio = dio ?? ApiClient.instance;

  final Dio _dio;

  @override
  Future<void> register({
    required String token,
    required String platform,
  }) async {
    await _dio.post<void>(
      '/api/v1/notifications/devices',
      data: {'token': token, 'platform': platform},
    );
  }

  @override
  Future<void> unregister({required String token}) async {
    await _dio.delete<void>(
      '/api/v1/notifications/devices',
      data: {'token': token},
    );
  }
}
