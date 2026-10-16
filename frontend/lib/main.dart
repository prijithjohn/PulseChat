import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import 'core/logging/error_logger.dart';
import 'core/routing/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/domain/models/auth_state.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
import 'features/call/domain/models/call_state.dart';
import 'features/call/presentation/providers/call_provider.dart';
import 'features/notifications/data/firebase_push_messaging_gateway.dart';
import 'features/notifications/presentation/providers/push_notification_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorLogger.setupGlobalHandlers();
  try {
    await FirebasePushMessagingGateway.initializeFirebase();
  } catch (error, stack) {
    ErrorLogger.log('main', error, stack);
  }
  try {
    await [
      Permission.microphone,
      Permission.camera,
      Permission.notification,
    ].request();
  } catch (error, stack) {
    ErrorLogger.log('permissions', error, stack);
  }
  runApp(const ProviderScope(child: PulseChatApp()));
}

class PulseChatApp extends ConsumerWidget {
  const PulseChatApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final isAuthenticated =
        ref.watch(authNotifierProvider).status == AuthStatus.authenticated;
    ref.watch(pushNotificationCoordinatorProvider);

    if (isAuthenticated) {
      ref.listen<CallState>(callProvider, (previous, next) {
        if (next.status == CallStatus.incoming &&
            next.callId != null &&
            next.callId != previous?.callId) {
          final currentLocation = router.routerDelegate.currentConfiguration.uri
              .toString();
          if (currentLocation != '/incoming-call') {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (router.routerDelegate.currentConfiguration.uri.toString() !=
                  '/incoming-call') {
                router.push('/incoming-call');
              }
            });
          }
        }
      });
    }

    return MaterialApp.router(
      title: 'PulseChat',
      theme: AppTheme.lightTheme,
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      routerConfig: router,
      debugShowCheckedModeBanner: false,
    );
  }
}
