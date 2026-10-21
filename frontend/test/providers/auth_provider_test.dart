import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pulsechat/features/auth/data/auth_repository.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/domain/models/user_model.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';

void main() {
  group('AuthState & Provider Tests', () {
    test('AuthState initial state is correct', () {
      final state = AuthState.initial();
      expect(state.status, AuthStatus.initial);
      expect(state.user, isNull);
      expect(state.errorMessage, isNull);
      expect(state.isLoading, isTrue);
      expect(state.isAuthenticated, isFalse);
    });

    test('AuthState copyWith preserves and overrides fields correctly', () {
      final dummyUser = UserModel(
        id: 'usr_test',
        name: 'John Doe',
        email: 'john@pulsecomm.org',
        phone: '+15550001111',
        isVerified: true,
        isActive: true,
        createdAt: DateTime.now(),
      );

      var state = AuthState.initial().copyWith(
        status: AuthStatus.authenticated,
        user: dummyUser,
      );

      expect(state.status, AuthStatus.authenticated);
      expect(state.isAuthenticated, isTrue);
      expect(state.user?.name, 'John Doe');

      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        errorMessage: 'Session expired',
      );

      expect(state.status, AuthStatus.unauthenticated);
      expect(state.isAuthenticated, isFalse);
      expect(state.errorMessage, 'Session expired');
    });

    test('ProviderContainer reads initial authNotifierProvider', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final state = container.read(authNotifierProvider);
      expect(state.status, AuthStatus.initial);
    });

    test('restores user before leaving startup state', () async {
      final user = _user();
      final response = Completer<UserModel?>();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            _FakeAuthRepository(() => response.future),
          ),
        ],
      );
      final subscription = container.listen(authNotifierProvider, (_, _) {});
      addTearDown(subscription.close);
      addTearDown(container.dispose);

      expect(container.read(authNotifierProvider).status, AuthStatus.initial);
      await Future<void>.delayed(Duration.zero);
      response.complete(user);
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(authNotifierProvider).status,
        AuthStatus.authenticated,
      );
      expect(container.read(authNotifierProvider).user?.id, user.id);
    });

    test('invalid saved session returns to unauthenticated state', () async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            _FakeAuthRepository(() async => null),
          ),
        ],
      );
      final subscription = container.listen(authNotifierProvider, (_, _) {});
      addTearDown(subscription.close);
      addTearDown(container.dispose);

      container.read(authNotifierProvider);
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(authNotifierProvider).status,
        AuthStatus.unauthenticated,
      );
    });

    test('transient restore failure remains retryable', () async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            _FakeAuthRepository(() async => throw StateError('offline')),
          ),
        ],
      );
      final subscription = container.listen(authNotifierProvider, (_, _) {});
      addTearDown(subscription.close);
      addTearDown(container.dispose);

      container.read(authNotifierProvider);
      await Future<void>.delayed(Duration.zero);

      expect(container.read(authNotifierProvider).status, AuthStatus.error);
      expect(container.read(authNotifierProvider).isLoading, isFalse);
    });

    test('logout failure does not discard the authenticated user', () async {
      final user = _user();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            _FakeAuthRepository(
              () async => user,
              logoutAction: () async => throw StateError('offline'),
            ),
          ),
        ],
      );
      final subscription = container.listen(authNotifierProvider, (_, _) {});
      addTearDown(subscription.close);
      addTearDown(container.dispose);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      await container.read(authNotifierProvider.notifier).logout();

      expect(container.read(authNotifierProvider).isAuthenticated, isTrue);
      expect(container.read(authNotifierProvider).user?.id, user.id);
      expect(container.read(authNotifierProvider).isLoading, isFalse);
    });
  });
}

UserModel _user() => UserModel(
  id: 'user-1',
  name: 'User One',
  email: 'user@example.com',
  phone: '+15550001111',
  isVerified: true,
  isActive: true,
  createdAt: DateTime.utc(2026),
);

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository(this._getMe, {this.logoutAction}) : super(dio: Dio());

  final Future<UserModel?> Function() _getMe;
  final Future<void> Function()? logoutAction;

  @override
  Future<UserModel?> getMe() => _getMe();

  @override
  Future<void> logout() async => logoutAction?.call();
}
