import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/routing/app_router.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';

void main() {
  group('authRedirect', () {
    test('keeps startup restoration on its loading route', () {
      expect(authRedirect(AuthStatus.initial, '/session'), isNull);
      expect(
        authRedirect(AuthStatus.initial, '/conversations/one'),
        '/session',
      );
    });

    test('opens conversations only after authentication is restored', () {
      expect(authRedirect(AuthStatus.authenticated, '/session'), '/');
      expect(
        authRedirect(AuthStatus.unauthenticated, '/conversations/one'),
        '/welcome',
      );
    });
  });
}
