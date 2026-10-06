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
import '../../features/call/presentation/screens/call_screen.dart';
import '../../features/call/presentation/screens/incoming_call_screen.dart';
import '../../features/conversation/presentation/screens/chat_screen.dart';
import '../../features/conversation/presentation/screens/conversation_list_screen.dart';
import '../../features/user/presentation/screens/blocked_users_screen.dart';
import '../../features/user/presentation/screens/profile_screen.dart';
import '../../features/user/presentation/screens/user_discovery_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authNotifierProvider);

  return GoRouter(
    initialLocation: '/welcome',
    redirect: (BuildContext context, GoRouterState state) {
      final status = authState.status;
      final location = state.matchedLocation;

      final isAuthRoute =
          location == '/welcome' ||
          location == '/login' ||
          location == '/register' ||
          location == '/create-password' ||
          location == '/verify-otp' ||
          location == '/verified' ||
          location == '/forgot-password' ||
          location == '/reset-password';

      // If authenticated, prevent staying on authentication pages
      if (status == AuthStatus.authenticated) {
        if (isAuthRoute) {
          return '/';
        }
        return null;
      }

      // If unauthenticated or error, prevent accessing protected pages
      if (status == AuthStatus.unauthenticated ||
          status == AuthStatus.error ||
          status == AuthStatus.initial) {
        if (!isAuthRoute) {
          return '/welcome';
        }
        return null;
      }

      return null;
    },
    routes: [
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
          final email = extra['email'] as String? ?? '';
          final purpose = extra['purpose'] as String? ?? 'registration';
          return OtpVerificationScreen(email: email, purpose: purpose);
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
          return ResetPasswordScreen(email: email);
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
        path: '/conversations/:id',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return ChatScreen(conversationId: id);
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
        path: '/incoming-call',
        builder: (context, state) => const IncomingCallScreen(),
      ),
      GoRoute(
        path: '/',
        builder: (context, state) => const ConversationListScreen(),
      ),
    ],
  );
});
