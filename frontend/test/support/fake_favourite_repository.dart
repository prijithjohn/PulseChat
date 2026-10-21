import 'dart:async';

import 'package:dio/dio.dart';
import 'package:pulsechat/features/favourites/data/favourite_repository.dart';
import 'package:pulsechat/features/favourites/domain/models/favourite_contact.dart';

FavouriteContact buildFavourite({
  required String userId,
  String? name,
  String? phone,
  String? bio,
  bool isActive = true,
  bool isBlocked = false,
  DateTime? createdAt,
}) {
  return FavouriteContact(
    id: 'favourite-$userId',
    favouriteUserId: userId,
    name: name ?? 'Favourite $userId',
    phone: phone ?? '+15550000000',
    bio: bio,
    isActive: isActive,
    isBlocked: isBlocked,
    createdAt: createdAt ?? DateTime.utc(2026, 10, 20, 10),
  );
}

class FakeFavouriteRepository extends FavouriteRepository {
  FakeFavouriteRepository({List<FavouriteContact> initial = const []})
    : _favourites = [...initial],
      super(dio: Dio());

  final List<FavouriteContact> _favourites;
  final List<String> addCalls = [];
  final List<String> removeCalls = [];
  int listCalls = 0;

  String? listError;
  String? addError;
  String? removeError;

  Completer<List<FavouriteContact>>? listCompleter;
  Completer<FavouriteContact>? addCompleter;
  Completer<void>? removeCompleter;

  FavouriteContact Function(String userId)? buildContact;

  @override
  Future<List<FavouriteContact>> listFavourites() async {
    listCalls++;
    if (listCompleter != null) return listCompleter!.future;
    if (listError != null) throw _dioError(listError!);
    return [..._favourites];
  }

  @override
  Future<FavouriteContact> addFavourite(String userId) async {
    addCalls.add(userId);
    if (addCompleter != null) {
      final favourite = await addCompleter!.future;
      _favourites.removeWhere((item) => item.favouriteUserId == userId);
      _favourites.add(favourite);
      return favourite;
    }
    if (addError != null) throw _dioError(addError!);

    final favourite =
        buildContact?.call(userId) ?? buildFavourite(userId: userId);
    _favourites.removeWhere((item) => item.favouriteUserId == userId);
    _favourites.add(favourite);
    return favourite;
  }

  @override
  Future<void> removeFavourite(String userId) async {
    removeCalls.add(userId);
    if (removeCompleter != null) {
      await removeCompleter!.future;
    }
    if (removeError != null) throw _dioError(removeError!);
    _favourites.removeWhere((item) => item.favouriteUserId == userId);
  }

  DioException _dioError(String detail) {
    final request = RequestOptions(path: '/api/v1/favourites');
    return DioException(
      requestOptions: request,
      response: Response<dynamic>(
        requestOptions: request,
        statusCode: 400,
        data: {'detail': detail},
      ),
    );
  }
}
