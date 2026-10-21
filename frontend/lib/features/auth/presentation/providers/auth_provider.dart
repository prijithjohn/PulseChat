import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_client.dart';
import '../../../favourites/presentation/providers/favourites_provider.dart';
import '../../data/auth_repository.dart';
import '../../domain/models/auth_state.dart';
import '../../domain/models/user_model.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository();
});

final authNotifierProvider = NotifierProvider<AuthNotifier, AuthState>(() {
  return AuthNotifier();
});

class AuthNotifier extends Notifier<AuthState> {
  late final AuthRepository _repository;
  int _operation = 0;

  /// Hooks that run before the session is revoked (e.g. releasing the
  /// device's push registration, which still requires a valid session).
  final List<Future<void> Function()> _logoutHooks = [];

  /// Registers a hook that runs before the logout request is sent.
  void registerLogoutHook(Future<void> Function() hook) {
    _logoutHooks.add(hook);
  }

  @override
  AuthState build() {
    _repository = ref.watch(authRepositoryProvider);
    void onAuthenticationFailed() {
      if (!ref.mounted) return;
      _operation++;
      state = AuthState.unauthenticated();
      ref.invalidate(favouritesProvider);
    }

    ApiClient.onAuthFailed = onAuthenticationFailed;
    ref.onDispose(() {
      if (ApiClient.onAuthFailed == onAuthenticationFailed) {
        ApiClient.onAuthFailed = null;
      }
    });
    Future.microtask(() => checkAuthStatus());
    return AuthState.initial();
  }

  Future<void> checkAuthStatus() async {
    final operation = ++_operation;
    if (state.status != AuthStatus.authenticated) {
      state = AuthState.initial();
    }
    try {
      final user = await _repository.getMe();
      if (operation != _operation) return;
      if (user != null) {
        state = AuthState.authenticated(user);
      } else {
        state = AuthState.unauthenticated();
        ref.invalidate(favouritesProvider);
      }
    } catch (error) {
      if (operation != _operation) return;
      state = AuthState.error('Could not restore your session: $error');
    }
  }

  Future<bool> login(String phone, String password) async {
    final operation = ++_operation;
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final user = await _repository.login(phone: phone, password: password);
      if (operation != _operation) return false;
      ref.invalidate(favouritesProvider);
      state = AuthState.authenticated(user);
      return true;
    } catch (e) {
      if (operation != _operation) return false;
      state = AuthState.unauthenticated(errorMessage: e.toString());
      return false;
    }
  }

  Future<Map<String, dynamic>?> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final res = await _repository.register(
        name: name,
        email: email,
        phone: phone,
        password: password,
      );
      state = state.copyWith(isLoading: false);
      return res;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
      return null;
    }
  }

  String? _resetPasswordToken;

  String? get resetPasswordToken => _resetPasswordToken;

  Future<bool> verifyOtp({
    String? email,
    String? phone,
    required String otp,
    String purpose = 'registration',
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await _repository.verifyOtp(
        email: email,
        phone: phone,
        otp: otp,
        purpose: purpose,
      );
      if (response['status'] != 'verified') {
        throw StateError('The verification response was invalid.');
      }
      _resetPasswordToken = purpose == 'password_reset'
          ? response['reset_token']?.toString()
          : null;
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
      _resetPasswordToken = null;
      return false;
    }
  }

  Future<Map<String, dynamic>?> resendOtp({
    String? email,
    String? phone,
    String purpose = 'registration',
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await _repository.resendOtp(
        email: email,
        phone: phone,
        purpose: purpose,
      );
      if (response['status'] != 'sent') {
        throw StateError('The resend response was invalid.');
      }
      state = state.copyWith(isLoading: false);
      return response;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
      return null;
    }
  }

  Future<void> logout() async {
    final operation = ++_operation;
    state = state.copyWith(isLoading: true);
    try {
      // Release device registrations first: they need a valid session.
      for (final hook in List.of(_logoutHooks)) {
        try {
          await hook();
        } catch (_) {
          // A failing hook must never block the logout.
        }
      }
      await _repository.logout();
      if (operation == _operation) {
        state = AuthState.unauthenticated();
        ref.invalidate(favouritesProvider);
      }
    } catch (error) {
      if (operation == _operation) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: error.toString(),
        );
      }
    }
  }

  void setUser(UserModel user) {
    _operation++;
    ref.invalidate(favouritesProvider);
    state = AuthState.authenticated(user);
  }

  void clearError() {
    state = state.copyWith(errorMessage: null);
  }
}
