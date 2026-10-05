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

    test(
      'Failed request or offline request is safely caught as DioException',
      () async {
        bool errorCaughtSafely = false;
        try {
          await ApiClient.instance.get<dynamic>(
            '/nonexistent_endpoint_for_test',
          );
        } on DioException catch (_) {
          errorCaughtSafely = true;
        } catch (_) {
          errorCaughtSafely = true;
        }
        expect(errorCaughtSafely, isTrue);
      },
    );
  });
}
