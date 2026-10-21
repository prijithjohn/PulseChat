import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../auth/domain/models/auth_tokens.dart';
import '../domain/models/block_status.dart';
import '../domain/models/blocked_user.dart';
import '../domain/models/user_profile.dart';
import '../domain/models/user_search_result.dart';

class UserRepository {
  final Dio _dio;

  UserRepository({Dio? dio}) : _dio = dio ?? ApiClient.instance;

  Future<UserProfile> getProfile() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/users/me');
    return UserProfile.fromJson(response.data!);
  }

  Future<UserProfile> updateProfile({String? name, String? bio}) async {
    final payload = <String, dynamic>{};
    if (name != null) payload['name'] = name;
    if (bio != null) payload['bio'] = bio;

    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/users/me',
      data: payload,
    );
    return UserProfile.fromJson(response.data!);
  }

  Future<List<UserSearchResult>> searchUsers({
    String? query,
    String? phone,
    String? name,
  }) async {
    final queryParams = <String, dynamic>{};
    if (query != null && query.isNotEmpty) queryParams['q'] = query;
    if (phone != null && phone.isNotEmpty) queryParams['phone'] = phone;
    if (name != null && name.isNotEmpty) queryParams['name'] = name;

    final response = await _dio.get<List<dynamic>>(
      '/api/v1/users/search',
      queryParameters: queryParams,
    );
    return (response.data ?? [])
        .map((item) => UserSearchResult.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<BlockedUser> blockUser(String blockedUserId) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/users/blocks',
      data: {'blocked_user_id': blockedUserId},
    );
    return BlockedUser.fromJson(response.data!);
  }

  Future<void> unblockUser(String blockedUserId) async {
    await _dio.delete<dynamic>('/api/v1/users/blocks/$blockedUserId');
  }

  Future<List<BlockedUser>> getBlockedUsers() async {
    final response = await _dio.get<List<dynamic>>('/api/v1/users/blocks');
    return (response.data ?? [])
        .map((item) => BlockedUser.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<BlockStatus> checkBlockStatus(String targetUserId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/users/blocks/check/$targetUserId',
    );
    return BlockStatus.fromJson(response.data!);
  }

  Future<void> deactivateAccount() async {
    await _dio.post<dynamic>('/api/v1/users/me/deactivate');
  }

  Future<AuthTokens> reactivateAccount({
    required String phone,
    required String password,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/users/reactivate',
      data: {'phone': phone, 'password': password},
    );
    final tokens = AuthTokens.fromJson(response.data!);
    await ApiClient.tokenStorage.saveTokens(
      accessToken: tokens.accessToken,
      refreshToken: tokens.refreshToken,
    );
    return tokens;
  }
}
