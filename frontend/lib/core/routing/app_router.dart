import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/domain/models/auth_state.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/auth/presentation/screens/change_password_screen.dart';
import '../../features/auth/presentation/screens/forgot_password_screen.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/otp_verification_screen.dart';
import '../../features/auth/presentation/screens/password_creation_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../features/auth/presentation/screens/reset_password_screen.dart';
import '../../features/auth/presentation/screens/verified_screen.dart';
import '../../features/auth/presentation/screens/welcome_screen.dart';
import '../../features/call/presentation/screens/call_history_screen.dart';
import '../../features/call/presentation/screens/call_screen.dart';
import '../../features/call/presentation/screens/incoming_call_screen.dart';
import '../../features/conversation/presentation/screens/chat_screen.dart';
import '../../features/conversation/presentation/screens/contact_info_screen.dart';
import '../../features/conversation/presentation/screens/conversation_list_screen.dart';
import '../../features/conversation/presentation/screens/conversation_search_screen.dart';
import '../../features/settings/presentation/screens/notification_settings_screen.dart';
import '../../features/settings/presentation/screens/theme_selection_screen.dart';
import '../../features/user/presentation/screens/blocked_users_screen.dart';
import '../../features/user/presentation/screens/profile_screen.dart';
import '../../features/user/presentation/screens/user_discovery_screen.dart';

final rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

final routerProvider = Provider<GoRouter>((ref) {
  final authRefresh = ValueNotifier<int>(0);
  ref.listen<AuthState>(authNotifierProvider, (previous, next) {
    if (previous?.status != next.status) authRefresh.value++;
  });

  final router = GoRouter(
    refreshListenable: authRefresh,
    initialLocation: '/session',
    redirect: (BuildContext context, GoRouterState state) {
      return authRedirect(
        ref.read(authNotifierProvider).status,
        state.matchedLocation,
      );
    },
    routes: [
      GoRoute(
        path: '/session',
        builder: (context, state) => const _SessionRestoringScreen(),
      ),
      GoRoute(
        path: '/welcome',
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/create-password',
        builder: (context, state) {
          final data = (state.extra as Map<String, dynamic>?) ?? {};
          return PasswordCreationScreen(registrationData: data);
        },
      ),
      GoRoute(
        path: '/verify-otp',
        builder: (context, state) {
          final extra = (state.extra as Map<String, dynamic>?) ?? {};
          final email = extra['email'] as String?;
          final phone = extra['phone'] as String?;
          final purpose = extra['purpose'] as String? ?? 'registration';
          final expiresIn = extra['expires_in'] as int? ?? 300;
          final resendCooldown = extra['resend_cooldown'] as int? ?? 60;
          return OtpVerificationScreen(
            email: email,
            phone: phone,
            purpose: purpose,
            expiresInSeconds: expiresIn,
            resendCooldownSeconds: resendCooldown,
          );
        },
      ),
      GoRoute(
        path: '/verified',
        builder: (context, state) => const VerifiedScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/reset-password',
        builder: (context, state) {
          final extra = (state.extra as Map<String, dynamic>?) ?? {};
          final email = extra['email'] as String? ?? '';
          final resetToken = extra['reset_token'] as String? ?? '';
          return ResetPasswordScreen(email: email, resetToken: resetToken);
        },
      ),
      GoRoute(
        path: '/change-password',
        builder: (context, state) => const ChangePasswordScreen(),
      ),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: '/discovery',
        builder: (context, state) => const UserDiscoveryScreen(),
      ),
      GoRoute(
        path: '/blocked-users',
        builder: (context, state) => const BlockedUsersScreen(),
      ),
      GoRoute(
        path: '/settings/theme',
        builder: (context, state) => const ThemeSelectionScreen(),
      ),
      GoRoute(
        path: '/settings/notifications',
        builder: (context, state) => const NotificationSettingsScreen(),
      ),
      GoRoute(
        path: '/conversations/:id',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return ChatScreen(conversationId: id);
        },
      ),
      GoRoute(
        path: '/conversations/:id/info',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return ContactInfoScreen(conversationId: id);
        },
      ),
      GoRoute(
        path: '/conversations/:id/search',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return ConversationSearchScreen(conversationId: id);
        },
      ),
      GoRoute(
        path: '/call/:conversationId',
        builder: (context, state) {
          final convId = state.pathParameters['conversationId'] ?? '';
          return CallScreen(conversationId: convId);
        },
      ),
      GoRoute(
        path: '/call-history',
        builder: (context, state) => const CallHistoryScreen(),
      ),
      GoRoute(
        path: '/incoming-call',
        builder: (context, state) => const IncomingCallScreen(),
      ),
      GoRoute(
        path: '/',
        builder: (context, state) => const ConversationListScreen(),
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
    authRefresh.dispose();
  });
  return router;
});

String? authRedirect(AuthStatus status, String location) {
  if (status == AuthStatus.initial || status == AuthStatus.error) {
    return location == '/session' ? null : '/session';
  }

  final isAuthRoute = {
    '/session',
    '/welcome',
    '/login',
    '/register',
    '/create-password',
    '/verify-otp',
    '/verified',
    '/forgot-password',
    '/reset-password',
  }.contains(location);

  if (status == AuthStatus.authenticated) {
    return isAuthRoute ? '/' : null;
  }
  if (status == AuthStatus.unauthenticated &&
      (!isAuthRoute || location == '/session')) {
    return '/welcome';
  }
  return null;
}

class _SessionRestoringScreen extends ConsumerWidget {
  const _SessionRestoringScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authNotifierProvider);
    return Scaffold(
      body: Center(
        child: authState.status == AuthStatus.error
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Unable to restore your session.'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => ref
                        .read(authNotifierProvider.notifier)
                        .checkAuthStatus(),
                    child: const Text('Retry'),
                  ),
                ],
              )
            : const CircularProgressIndicator(),
      ),
    );
  }
}
