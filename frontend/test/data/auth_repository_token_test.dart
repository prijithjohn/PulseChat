import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/storage/token_storage.dart';
import 'package:pulsechat/features/auth/data/auth_repository.dart';

void main() {
  group('AuthRepository.getValidAccessToken', () {
    test('returns an unexpired access token without refreshing', () async {
      final storage = _FakeTokenStorage(
        accessToken: _jwt(
          expiresAt: DateTime.now().add(const Duration(minutes: 10)),
        ),
        refreshToken: 'refresh-token',
      );
      final adapter = _RecordingAdapter(
        (_) async => fail('refresh should not be called'),
      );
      final repository = _repository(adapter, storage);

      final token = await repository.getValidAccessToken();

      expect(token, storage.accessToken);
      expect(adapter.requests, isEmpty);
    });

    test('refreshes an expired access token before use', () async {
      final expiredToken = _jwt(
        expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      final freshToken = _jwt(
        expiresAt: DateTime.now().add(const Duration(minutes: 15)),
      );
      final storage = _FakeTokenStorage(
        accessToken: expiredToken,
        refreshToken: 'refresh-token',
      );
      final adapter = _RecordingAdapter((options) async {
        expect(options.path, '/api/v1/auth/refresh');
        expect(options.data, {'refresh_token': 'refresh-token'});
        return _jsonResponse({
          'access_token': freshToken,
          'refresh_token': 'refresh-token',
          'token_type': 'bearer',
          'expires_in': 900,
        });
      });
      final repository = _repository(adapter, storage);

      final token = await repository.getValidAccessToken();

      expect(token, freshToken);
      expect(storage.accessToken, freshToken);
      expect(adapter.requests, ['/api/v1/auth/refresh']);
    });

    test('refreshes when the access token is missing', () async {
      final freshToken = _jwt(
        expiresAt: DateTime.now().add(const Duration(minutes: 15)),
      );
      final storage = _FakeTokenStorage(refreshToken: 'refresh-token');
      final adapter = _RecordingAdapter(
        (_) async => _jsonResponse({
          'access_token': freshToken,
          'refresh_token': 'refresh-token',
          'token_type': 'bearer',
          'expires_in': 900,
        }),
      );
      final repository = _repository(adapter, storage);

      final token = await repository.getValidAccessToken();

      expect(token, freshToken);
      expect(storage.accessToken, freshToken);
    });

    test('clears tokens when the refresh token is rejected', () async {
      final storage = _FakeTokenStorage(
        accessToken: _jwt(
          expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
        refreshToken: 'revoked-refresh-token',
      );
      final adapter = _RecordingAdapter(
        (_) async => _jsonResponse({'detail': 'Session revoked'}, 401),
      );
      final repository = _repository(adapter, storage);

      final token = await repository.getValidAccessToken();

      expect(token, isNull);
      expect(storage.accessToken, isNull);
      expect(storage.refreshToken, isNull);
    });

    test('coalesces concurrent refresh requests', () async {
      final freshToken = _jwt(
        expiresAt: DateTime.now().add(const Duration(minutes: 15)),
      );
      final storage = _FakeTokenStorage(
        accessToken: _jwt(
          expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
        refreshToken: 'refresh-token',
      );
      final refreshStarted = Completer<void>();
      final adapter = _RecordingAdapter((_) async {
        if (!refreshStarted.isCompleted) refreshStarted.complete();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return _jsonResponse({
          'access_token': freshToken,
          'refresh_token': 'refresh-token',
          'token_type': 'bearer',
          'expires_in': 900,
        });
      });
      final repository = _repository(adapter, storage);

      final first = repository.getValidAccessToken();
      await refreshStarted.future;
      final second = repository.getValidAccessToken();
      final results = await Future.wait([first, second]);

      expect(results, [freshToken, freshToken]);
      expect(adapter.requests, ['/api/v1/auth/refresh']);
    });
  });

  group('AuthRepository.getMe', () {
    test(
      'refreshes before calling /auth/me when the token is expired',
      () async {
        final storage = _FakeTokenStorage(
          accessToken: _jwt(
            expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
          refreshToken: 'refresh-token',
        );
        final freshToken = _jwt(
          expiresAt: DateTime.now().add(const Duration(minutes: 15)),
        );
        final adapter = _RecordingAdapter((options) async {
          if (options.path == '/api/v1/auth/refresh') {
            return _jsonResponse({
              'access_token': freshToken,
              'refresh_token': 'refresh-token',
              'token_type': 'bearer',
              'expires_in': 900,
            });
          }
          expect(options.path, '/api/v1/auth/me');
          return _jsonResponse({
            'id': 'user-1',
            'name': 'Test User',
            'email': 'user@example.com',
            'phone': '+10000000000',
            'is_verified': true,
            'is_active': true,
            'created_at': '2026-01-01T00:00:00Z',
          });
        });
        final repository = _repository(adapter, storage);

        final user = await repository.getMe();

        expect(user?.id, 'user-1');
        expect(adapter.requests, ['/api/v1/auth/refresh', '/api/v1/auth/me']);
      },
    );

    test('does not call the API when no tokens are stored', () async {
      final storage = _FakeTokenStorage();
      final adapter = _RecordingAdapter(
        (_) async => fail('no request should be made without tokens'),
      );
      final repository = _repository(adapter, storage);

      final user = await repository.getMe();

      expect(user, isNull);
      expect(adapter.requests, isEmpty);
    });
  });
}

AuthRepository _repository(_RecordingAdapter adapter, TokenStorage storage) {
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
    ..httpClientAdapter = adapter;
  return AuthRepository(dio: dio, tokenStorage: storage);
}

String _jwt({required DateTime expiresAt}) {
  String encode(Map<String, dynamic> claims) =>
      base64Url.encode(utf8.encode(jsonEncode(claims))).replaceAll('=', '');
  return '${encode({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${encode({'sub': 'user-1', 'exp': expiresAt.toUtc().millisecondsSinceEpoch ~/ 1000})}.'
      'signature';
}

ResponseBody _jsonResponse(Map<String, dynamic> body, [int statusCode = 200]) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<String> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.path);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeTokenStorage extends TokenStorage {
  _FakeTokenStorage({this.accessToken, this.refreshToken});

  String? accessToken;
  String? refreshToken;

  @override
  Future<String?> getAccessToken() async => accessToken;

  @override
  Future<String?> getRefreshToken() async => refreshToken;

  @override
  Future<void> saveAccessToken(String token) async {
    accessToken = token;
  }

  @override
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    this.accessToken = accessToken;
    this.refreshToken = refreshToken;
  }

  @override
  Future<void> clearTokens() async {
    accessToken = null;
    refreshToken = null;
  }
}
