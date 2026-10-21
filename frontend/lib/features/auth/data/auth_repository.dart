import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';
import '../domain/models/auth_tokens.dart';
import '../domain/models/user_model.dart';

class AuthRepository {
  final Dio _dio;
  final TokenStorage _tokenStorage;
  Future<String?>? _refreshInFlight;

  AuthRepository({Dio? dio, TokenStorage? tokenStorage})
    : _dio = dio ?? ApiClient.instance,
      _tokenStorage = tokenStorage ?? ApiClient.tokenStorage;

  Future<Map<String, dynamic>> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/register',
        data: {
          'name': name,
          'email': email,
          'phone': phone,
          'password': password,
        },
      );
      return res.data ?? {};
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<Map<String, dynamic>> verifyOtp({
    String? email,
    String? phone,
    required String otp,
    String purpose = 'registration',
  }) async {
    try {
      final data = <String, dynamic>{'otp': otp, 'purpose': purpose};
      if (email != null && email.isNotEmpty) data['email'] = email;
      if (phone != null && phone.isNotEmpty) data['phone'] = phone;

      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/verify-otp',
        data: data,
      );
      return res.data ?? {};
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<Map<String, dynamic>> resendOtp({
    String? email,
    String? phone,
    String purpose = 'registration',
  }) async {
    try {
      final data = <String, dynamic>{'purpose': purpose};
      if (email != null && email.isNotEmpty) data['email'] = email;
      if (phone != null && phone.isNotEmpty) data['phone'] = phone;

      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/resend-otp',
        data: data,
      );
      return res.data ?? {};
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<UserModel> login({
    required String phone,
    required String password,
    String? deviceInfo,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/login',
        data: {
          'phone': phone,
          'password': password,
          'device_info': ?deviceInfo,
        },
      );

      final data = res.data ?? {};
      final tokens = AuthTokens.fromJson(data);
      final user = UserModel.fromJson(data['user'] as Map<String, dynamic>);

      await _tokenStorage.saveTokens(
        accessToken: tokens.accessToken,
        refreshToken: tokens.refreshToken,
      );

      return user;
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<void> logout() async {
    try {
      await _dio.post<Map<String, dynamic>>('/api/v1/auth/logout');
      await _tokenStorage.clearTokens();
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await _tokenStorage.clearTokens();
        return;
      }
      rethrow;
    }
  }

  /// Returns a usable access token, refreshing it when it is about to expire.
  ///
  /// Both the WebSocket client and session restore use this so an expired
  /// access token is never sent to the backend. Refreshes are coalesced so
  /// concurrent callers cannot issue duplicate refresh requests.
  Future<String?> getValidAccessToken({
    Duration refreshLeeway = const Duration(seconds: 30),
  }) async {
    final accessToken = await _tokenStorage.getAccessToken();
    if (accessToken != null &&
        accessToken.isNotEmpty &&
        !_isTokenExpiring(accessToken, refreshLeeway)) {
      return accessToken;
    }

    final refreshToken = await _tokenStorage.getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      if (accessToken != null && accessToken.isNotEmpty) {
        await _tokenStorage.clearTokens();
      }
      return null;
    }

    final pending = _refreshInFlight;
    if (pending != null) return pending;

    final future = _refreshAccessToken(refreshToken);
    _refreshInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
      }
    }
  }

  Future<String?> _refreshAccessToken(String refreshToken) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: {'refresh_token': refreshToken},
      );
      final accessToken = res.data?['access_token'] as String?;
      if (accessToken == null || accessToken.isEmpty) {
        await _tokenStorage.clearTokens();
        return null;
      }
      await _tokenStorage.saveAccessToken(accessToken);
      return accessToken;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        await _tokenStorage.clearTokens();
        return null;
      }
      rethrow;
    }
  }

  bool _isTokenExpiring(String token, Duration leeway) {
    final parts = token.split('.');
    if (parts.length != 3) return false;
    try {
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final claims = jsonDecode(payload);
      if (claims is! Map) return false;
      final exp = claims['exp'];
      if (exp is! num) return false;
      final expiresAt = DateTime.fromMillisecondsSinceEpoch(
        exp.toInt() * 1000,
        isUtc: true,
      );
      return !expiresAt.isAfter(DateTime.now().toUtc().add(leeway));
    } catch (_) {
      return false;
    }
  }

  Future<UserModel?> getMe() async {
    try {
      final token = await getValidAccessToken();
      if (token == null || token.isEmpty) return null;

      final res = await _dio.get<Map<String, dynamic>>('/api/v1/auth/me');
      if (res.data != null) {
        return UserModel.fromJson(res.data!);
      }
      return null;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        await _tokenStorage.clearTokens();
        return null;
      }
      throw _handleDioError(e);
    }
  }

  Future<Map<String, dynamic>> forgotPassword({
    String? email,
    String? phone,
  }) async {
    try {
      final data = <String, dynamic>{};
      if (email != null && email.isNotEmpty) data['email'] = email;
      if (phone != null && phone.isNotEmpty) data['phone'] = phone;

      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/forgot-password',
        data: data,
      );
      return res.data ?? {};
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<Map<String, dynamic>> resetPassword({
    required String resetToken,
    required String newPassword,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/reset-password',
        data: {'reset_token': resetToken, 'new_password': newPassword},
      );
      return res.data ?? {};
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  Future<Map<String, dynamic>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/change-password',
        data: {
          'current_password': currentPassword,
          'new_password': newPassword,
        },
      );
      return res.data ?? {};
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  String _handleDioError(DioException e) {
    if (e.response?.data is Map) {
      final detail = (e.response?.data as Map)['detail'];
      if (detail != null) return detail.toString();
      final msg = (e.response?.data as Map)['message'];
      if (msg != null) return msg.toString();
    }
    return e.message ?? 'An unexpected network error occurred.';
  }
}
