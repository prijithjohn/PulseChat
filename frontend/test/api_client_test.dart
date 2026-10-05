import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/config/api_config.dart';
import 'package:pulsechat/core/network/api_client.dart';

void main() {
  group('ApiClient Foundation Integration (Checkpoint D)', () {
    test('Dio initializes with expected base configuration', () {
      final client = ApiClient.instance;
      expect(client, isNotNull);
      expect(client.options.baseUrl, equals(ApiConfig.baseUrl));
      expect(
        client.options.headers['Content-Type'],
        equals('application/json'),
      );
    });

    test('checkHealth returns true and handles /health successfully when backend is live', () async {
      final isHealthy = await ApiClient.checkHealth();
      expect(isHealthy, isTrue);
    });

    test(
      'Failed request to nonexistent endpoint does not crash the application',
      () async {
        bool errorCaughtSafely = false;
        try {
          await ApiClient.instance.get<dynamic>(
            '/nonexistent_endpoint_for_test',
          );
        } on DioException catch (e) {
          errorCaughtSafely = true;
          expect(e.response?.statusCode, equals(404));
        } catch (_) {
          errorCaughtSafely = true;
        }
        expect(errorCaughtSafely, isTrue);
      },
    );
  });
}
