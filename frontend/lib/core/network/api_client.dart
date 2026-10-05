import 'package:dio/dio.dart';

import '../config/api_config.dart';

/// Singleton Dio HTTP client configured for the PulseChat backend.
///
/// All network calls in the app should go through [ApiClient.instance].
class ApiClient {
  ApiClient._();

  static Dio? _instance;

  static Dio get instance {
    _instance ??= _createDio();
    return _instance!;
  }

  static Dio _createDio() {
    return Dio(
      BaseOptions(
        baseUrl: ApiConfig.baseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        headers: {'Content-Type': 'application/json'},
      ),
    );
  }

  /// Call [GET /health] and return true when the backend responds with status ok.
  ///
  /// Returns false on any network or server error — never throws.
  static Future<bool> checkHealth() async {
    try {
      final response = await instance.get<Map<String, dynamic>>('/health');
      return response.statusCode == 200 && response.data?['status'] == 'ok';
    } on DioException catch (_) {
      return false;
    } catch (_) {
      return false;
    }
  }
}
