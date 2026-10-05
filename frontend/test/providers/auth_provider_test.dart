import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
      expect(state.isLoading, isFalse);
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
  });
}
