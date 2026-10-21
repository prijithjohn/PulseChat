import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/network/api_client.dart';
import 'package:pulsechat/features/auth/data/auth_repository.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/domain/models/user_model.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/favourites/presentation/providers/favourites_provider.dart';

import '../../support/fake_favourite_repository.dart';

void main() {
  test('logout clears the previous account favourites', () async {
    final container = await _authenticatedContainer();
    final notifier = container.read(favouritesProvider.notifier);
    await notifier.loadFavourites();
    expect(container.read(favouritesProvider).favourites, hasLength(1));

    await container.read(authNotifierProvider.notifier).logout();

    expect(
      container.read(authNotifierProvider).status,
      AuthStatus.unauthenticated,
    );
    final state = container.read(favouritesProvider);
    expect(state.favourites, isEmpty);
    expect(state.hasLoaded, isFalse);
  });

  test(
    'authentication failure clears the previous account favourites',
    () async {
      final container = await _authenticatedContainer();
      final notifier = container.read(favouritesProvider.notifier);
      await notifier.loadFavourites();
      expect(container.read(favouritesProvider).favourites, hasLength(1));

      final previous = ApiClient.onAuthFailed;
      ApiClient.onAuthFailed!();
      addTearDown(() => ApiClient.onAuthFailed = previous);

      expect(
        container.read(authNotifierProvider).status,
        AuthStatus.unauthenticated,
      );
      final state = container.read(favouritesProvider);
      expect(state.favourites, isEmpty);
      expect(state.hasLoaded, isFalse);
    },
  );
}

Future<ProviderContainer> _authenticatedContainer() async {
  final favouriteRepository = FakeFavouriteRepository(
    initial: [buildFavourite(userId: 'user-1')],
  );
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(_FakeAuthRepository(_user)),
      favouriteRepositoryProvider.overrideWithValue(favouriteRepository),
    ],
  );
  addTearDown(container.dispose);

  container.read(authNotifierProvider.notifier);
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
    if (container.read(authNotifierProvider).status ==
        AuthStatus.authenticated) {
      break;
    }
  }
  expect(container.read(authNotifierProvider).status, AuthStatus.authenticated);
  return container;
}

final _user = UserModel(
  id: 'me-1',
  name: 'User One',
  email: 'user@example.com',
  phone: '+15550001111',
  isVerified: true,
  isActive: true,
  createdAt: DateTime.utc(2026),
);

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository(this.user) : super(dio: Dio());

  final UserModel user;

  @override
  Future<UserModel?> getMe() async => user;

  @override
  Future<void> logout() async {}
}
