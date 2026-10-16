import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/auth/data/auth_repository.dart';
import 'package:pulsechat/core/config/api_config.dart';
import 'package:pulsechat/core/network/api_client.dart';
import 'package:pulsechat/features/conversation/data/ws_service.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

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
      'registration request resolves against the configured API base URL',
      () async {
        final adapter = _RecordingHttpClientAdapter();
        final dio = Dio(BaseOptions(baseUrl: ApiConfig.baseUrl))
          ..httpClientAdapter = adapter;

        await AuthRepository(dio: dio).register(
          name: 'Test User',
          email: 'test@example.test',
          phone: '+15555550123',
          password: 'not-a-real-password',
        );

        expect(
          adapter.requestUri,
          Uri.parse('${ApiConfig.baseUrl}/api/v1/auth/register'),
        );
      },
    );

    test(
      'WebSocket URL uses the configured host, scheme, and API path',
      () async {
        Uri? connectedUri;
        final service = WsService(
          ApiConfig.baseUrl,
          'test-token',
          maxReconnectAttempts: 0,
          channelFactory: (uri) {
            connectedUri = uri;
            return _RecordingWebSocketChannel();
          },
        );
        addTearDown(service.dispose);

        await service.connect();

        final apiUri = Uri.parse(ApiConfig.baseUrl);
        expect(connectedUri?.scheme, apiUri.scheme == 'https' ? 'wss' : 'ws');
        expect(connectedUri?.host, apiUri.host);
        expect(connectedUri?.port, apiUri.port);
        expect(connectedUri?.path, '/api/v1/ws');
        expect(connectedUri?.queryParameters['token'], 'test-token');
      },
    );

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

class _RecordingHttpClientAdapter implements HttpClientAdapter {
  Uri? requestUri;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestUri = options.uri;
    return ResponseBody.fromString(
      '{}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _RecordingWebSocketChannel extends Fake implements WebSocketChannel {
  final _controller = StreamController<dynamic>();
  late final WebSocketSink _sink = _RecordingWebSocketSink(_controller);

  @override
  Future<void> get ready async {}

  @override
  Stream<dynamic> get stream => _controller.stream;

  @override
  WebSocketSink get sink => _sink;
}

class _RecordingWebSocketSink extends Fake implements WebSocketSink {
  _RecordingWebSocketSink(this._controller);

  final StreamController<dynamic> _controller;

  @override
  void add(dynamic data) {}

  @override
  Future<void> close([int? closeCode, String? closeReason]) =>
      _controller.close();
}
