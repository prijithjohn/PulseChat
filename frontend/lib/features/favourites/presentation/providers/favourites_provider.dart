import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/favourite_repository.dart';
import '../../domain/models/favourite_contact.dart';

class FavouritesState {
  final List<FavouriteContact> favourites;
  final bool isLoading;
  final bool hasLoaded;
  final String? errorMessage;
  final Set<String> busyUserIds;

  const FavouritesState({
    this.favourites = const [],
    this.isLoading = false,
    this.hasLoaded = false,
    this.errorMessage,
    this.busyUserIds = const {},
  });

  bool isFavourite(String userId) {
    return favourites.any((favourite) => favourite.favouriteUserId == userId);
  }

  bool isBusy(String userId) => busyUserIds.contains(userId);

  FavouritesState copyWith({
    List<FavouriteContact>? favourites,
    bool? isLoading,
    bool? hasLoaded,
    String? errorMessage,
    bool clearError = false,
    Set<String>? busyUserIds,
  }) {
    return FavouritesState(
      favourites: favourites ?? this.favourites,
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      busyUserIds: busyUserIds ?? this.busyUserIds,
    );
  }
}

final favouriteRepositoryProvider = Provider<FavouriteRepository>((ref) {
  return FavouriteRepository();
});

class FavouritesNotifier extends Notifier<FavouritesState> {
  bool _loadInFlight = false;
  int _generation = 0;

  FavouriteRepository get _repository => ref.read(favouriteRepositoryProvider);

  @override
  FavouritesState build() {
    _generation++;
    _loadInFlight = false;
    ref.watch(favouriteRepositoryProvider);
    return const FavouritesState();
  }

  Future<void> loadFavourites({bool force = false}) async {
    if (_loadInFlight) return;
    if (!force && state.hasLoaded) return;

    final generation = _generation;
    _loadInFlight = true;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final favourites = await _repository.listFavourites();
      if (!ref.mounted || generation != _generation) return;
      state = state.copyWith(
        favourites: favourites,
        isLoading: false,
        hasLoaded: true,
        clearError: true,
      );
    } on DioException catch (e) {
      if (!ref.mounted || generation != _generation) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: _dioMessage(e, 'Failed to load favourites.'),
      );
    } catch (_) {
      if (!ref.mounted || generation != _generation) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'An unexpected error occurred.',
      );
    } finally {
      if (generation == _generation) _loadInFlight = false;
    }
  }

  /// Returns `null` on success or a user-facing error message.
  ///
  /// The row is updated only after the backend confirms the relationship, so
  /// a failed request never leaves a decorative local star behind.
  Future<String?> addFavourite(String userId) async {
    if (state.isBusy(userId)) return null;
    final generation = _generation;
    state = state.copyWith(busyUserIds: {...state.busyUserIds, userId});
    try {
      final favourite = await _repository.addFavourite(userId);
      if (!ref.mounted || generation != _generation) return null;
      final others = state.favourites
          .where((item) => item.favouriteUserId != userId)
          .toList();
      final updated = [...others, favourite]..sort(_compareFavourites);
      state = state.copyWith(favourites: updated, clearError: true);
      return null;
    } on DioException catch (e) {
      if (generation != _generation) return null;
      return _dioMessage(e, 'Could not add this contact to favourites.');
    } catch (_) {
      if (generation != _generation) return null;
      return 'Could not add this contact to favourites.';
    } finally {
      if (ref.mounted && generation == _generation) {
        state = state.copyWith(
          busyUserIds: {...state.busyUserIds}..remove(userId),
        );
      }
    }
  }

  Future<String?> removeFavourite(String userId) async {
    if (state.isBusy(userId)) return null;
    final generation = _generation;
    state = state.copyWith(busyUserIds: {...state.busyUserIds, userId});
    try {
      await _repository.removeFavourite(userId);
      if (!ref.mounted || generation != _generation) return null;
      state = state.copyWith(
        favourites: state.favourites
            .where((item) => item.favouriteUserId != userId)
            .toList(),
        clearError: true,
      );
      return null;
    } on DioException catch (e) {
      if (generation != _generation) return null;
      return _dioMessage(e, 'Could not remove this contact from favourites.');
    } catch (_) {
      if (generation != _generation) return null;
      return 'Could not remove this contact from favourites.';
    } finally {
      if (ref.mounted && generation == _generation) {
        state = state.copyWith(
          busyUserIds: {...state.busyUserIds}..remove(userId),
        );
      }
    }
  }

  Future<String?> setFavourite(String userId, {required bool favourite}) {
    return favourite ? addFavourite(userId) : removeFavourite(userId);
  }

  /// Drop a contact from the local list after an authoritative server action
  /// has already removed the relationship (for example, deleting the chat).
  ///
  /// This deliberately does not call the API: the backend removes the
  /// favourite in the same transaction as the conversation deletion, and a
  /// second request would only add latency. A later reload remains the final
  /// source of truth if the server state changes elsewhere.
  void forgetContact(String userId) {
    state = state.copyWith(
      favourites: state.favourites
          .where((item) => item.favouriteUserId != userId)
          .toList(),
      busyUserIds: {...state.busyUserIds}..remove(userId),
      clearError: true,
    );
  }

  void clear() {
    _generation++;
    _loadInFlight = false;
    state = const FavouritesState();
  }

  static int _compareFavourites(FavouriteContact a, FavouriteContact b) {
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    if (byName != 0) return byName;
    return a.createdAt.compareTo(b.createdAt);
  }

  static String _dioMessage(DioException error, String fallback) {
    final data = error.response?.data;
    if (data is Map && data['detail'] != null) {
      return data['detail'].toString();
    }
    return fallback;
  }
}

final favouritesProvider =
    NotifierProvider<FavouritesNotifier, FavouritesState>(
      FavouritesNotifier.new,
    );
