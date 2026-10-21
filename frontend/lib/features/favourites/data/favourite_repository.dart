import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../domain/models/favourite_contact.dart';

class FavouriteRepository {
  final Dio _dio;

  FavouriteRepository({Dio? dio}) : _dio = dio ?? ApiClient.instance;

  Future<List<FavouriteContact>> listFavourites() async {
    final response = await _dio.get<List<dynamic>>('/api/v1/favourites');
    return (response.data ?? [])
        .map((item) => FavouriteContact.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<FavouriteContact> addFavourite(String userId) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/favourites/$userId',
    );
    return FavouriteContact.fromJson(response.data!);
  }

  Future<void> removeFavourite(String userId) async {
    await _dio.delete<dynamic>('/api/v1/favourites/$userId');
  }
}
