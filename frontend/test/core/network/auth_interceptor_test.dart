import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/network/auth_interceptor.dart';
import 'package:pulsechat/core/storage/token_storage.dart';
import 'package:pulsechat/features/auth/data/auth_repository.dart';

void main() {
  test('restores a refresh-token-only session and persists the renewed access token', () async {
    final storage = _MemoryTokenStorage(refreshToken: 'session.secret');
    var protectedRequests = 0;
    final adapter = _FakeAdapter((options) async {
      if (options.path.endsWith('/auth/refresh')) {
        expect(options.data, {'refresh_token': 'session.secret'});
        return _jsonResponse(200, {'access_token': 'fresh-access'});
      }
      protectedRequests++;
      if (options.headers['Authorization'] == 'Bearer fresh-access') {
        return _jsonResponse(200, {
          'id': 'user-1',
          'name': 'User One',
          'email': 'user@example.com',
          'phone': '+15550001111',
          'is_verified': true,
          'is_active': true,
          'created_at': '2026-10-13T00:00:00Z',
        });
      }
      return _jsonResponse(401, {'detail': 'Expired access token'});
    });
    final dio = _createDio(storage, adapter);
    final repository = AuthRepository(dio: dio, tokenStorage: storage);

    final user = await repository.getMe();

    expect(user?.id, 'user-1');
    expect(protectedRequests, 2);
    expect(storage.accessToken, 'fresh-access');
    expect(storage.refreshToken, 'session.secret');
  });

  test('transient refresh failure preserves stored credentials', () async {
    final storage = _MemoryTokenStorage(
      accessToken: 'expired-access',
      refreshToken: 'session.secret',
    );
    var authenticationFailed = false;
    final adapter = _FakeAdapter((options) async {
      if (options.path.endsWith('/auth/refresh')) {
        return _jsonResponse(503, {'detail': 'Unavailable'});
      }
      return _jsonResponse(401, {'detail': 'Expired access token'});
    });
    final dio = _createDio(
      storage,
      adapter,
      onAuthenticationFailed: () => authenticationFailed = true,
    );

    await expectLater(
      dio.get<dynamic>('/protected'),
      throwsA(isA<DioException>()),
    );

    expect(storage.accessToken, 'expired-access');
    expect(storage.refreshToken, 'session.secret');
    expect(authenticationFailed, isFalse);
  });

  test(
    'definitively rejected refresh clears tokens and signals logout',
    () async {
      final storage = _MemoryTokenStorage(
        accessToken: 'expired-access',
        refreshToken: 'revoked.secret',
      );
      var authenticationFailed = false;
      final adapter = _FakeAdapter((options) async {
        if (options.path.endsWith('/auth/refresh')) {
          return _jsonResponse(401, {'detail': 'Session expired'});
        }
        return _jsonResponse(401, {'detail': 'Expired access token'});
      });
      final dio = _createDio(
        storage,
        adapter,
        onAuthenticationFailed: () => authenticationFailed = true,
      );

      await expectLater(
        dio.get<dynamic>('/protected'),
        throwsA(isA<DioException>()),
      );

      expect(storage.accessToken, isNull);
      expect(storage.refreshToken, isNull);
      expect(authenticationFailed, isTrue);
    },
  );
}

Dio _createDio(
  _MemoryTokenStorage storage,
  _FakeAdapter adapter, {
  void Function()? onAuthenticationFailed,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://pulsechat.test'))
    ..httpClientAdapter = adapter;
  dio.interceptors.add(
    AuthInterceptor(
      tokenStorage: storage,
      dio: dio,
      onAuthenticationFailed: onAuthenticationFailed,
      refreshDioFactory: (options) => Dio(options)..httpClientAdapter = adapter,
    ),
  );
  return dio;
}

ResponseBody _jsonResponse(int statusCode, Map<String, dynamic> body) =>
    ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

class _MemoryTokenStorage extends TokenStorage {
  _MemoryTokenStorage({this.accessToken, this.refreshToken}) : super();

  String? accessToken;
  String? refreshToken;

  @override
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    this.accessToken = accessToken;
    this.refreshToken = refreshToken;
  }

  @override
  Future<void> saveAccessToken(String accessToken) async {
    this.accessToken = accessToken;
  }

  @override
  Future<String?> getAccessToken() async => accessToken;

  @override
  Future<String?> getRefreshToken() async => refreshToken;

  @override
  Future<void> clearTokens() async {
    accessToken = null;
    refreshToken = null;
  }
}

class _FakeAdapter extends Fake implements HttpClientAdapter {
  _FakeAdapter(this._respond);

  final Future<ResponseBody> Function(RequestOptions options) _respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _respond(options);

  @override
  void close({bool force = false}) {}
}
