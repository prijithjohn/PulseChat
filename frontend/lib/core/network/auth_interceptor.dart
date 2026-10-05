import 'dart:async';

import 'package:dio/dio.dart';

import '../storage/token_storage.dart';

class AuthInterceptor extends QueuedInterceptor {
  final TokenStorage tokenStorage;
  final Dio dio;
  final void Function()? onAuthenticationFailed;

  bool _isRefreshing = false;

  AuthInterceptor({
    required this.tokenStorage,
    required this.dio,
    this.onAuthenticationFailed,
  });

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    // Avoid attaching token to public auth endpoints
    final path = options.path;
    final isAuthPublic =
        path.contains('/auth/login') ||
        path.contains('/auth/register') ||
        path.contains('/auth/verify-otp') ||
        path.contains('/auth/resend-otp') ||
        path.contains('/auth/refresh') ||
        path.contains('/auth/forgot-password') ||
        path.contains('/auth/reset-password') ||
        path.contains('/health');

    if (!isAuthPublic) {
      final token = await tokenStorage.getAccessToken();
      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }

    return handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (err.response?.statusCode == 401) {
      final requestPath = err.requestOptions.path;
      // Do not attempt refresh on refresh endpoint or login endpoint
      if (requestPath.contains('/auth/refresh') ||
          requestPath.contains('/auth/login')) {
        await tokenStorage.clearTokens();
        onAuthenticationFailed?.call();
        return handler.next(err);
      }

      if (!_isRefreshing) {
        _isRefreshing = true;
        try {
          final refreshToken = await tokenStorage.getRefreshToken();
          if (refreshToken == null || refreshToken.isEmpty) {
            await tokenStorage.clearTokens();
            onAuthenticationFailed?.call();
            return handler.next(err);
          }

          // Use clean Dio instance without interceptors for refresh call
          final refreshDio = Dio(
            BaseOptions(
              baseUrl: dio.options.baseUrl,
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 10),
              headers: {'Content-Type': 'application/json'},
            ),
          );

          final response = await refreshDio.post<Map<String, dynamic>>(
            '/api/v1/auth/refresh',
            data: {'refresh_token': refreshToken},
          );

          if (response.statusCode == 200 && response.data != null) {
            final newAccessToken = response.data!['access_token'] as String;
            await tokenStorage.saveAccessToken(newAccessToken);

            // Retry original request with new access token
            final options = err.requestOptions;
            options.headers['Authorization'] = 'Bearer $newAccessToken';

            final retryResponse = await dio.fetch(options);
            return handler.resolve(retryResponse);
          } else {
            await tokenStorage.clearTokens();
            onAuthenticationFailed?.call();
          }
        } catch (_) {
          await tokenStorage.clearTokens();
          onAuthenticationFailed?.call();
        } finally {
          _isRefreshing = false;
        }
      }
    }

    return handler.next(err);
  }
}
