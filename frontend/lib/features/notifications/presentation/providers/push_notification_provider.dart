import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/routing/app_router.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../conversation/presentation/providers/message_provider.dart';
import '../../application/push_notification_coordinator.dart';
import '../../data/api_push_device_repository.dart';
import '../../data/firebase_push_messaging_gateway.dart';

final pushNotificationCoordinatorProvider =
    Provider<PushNotificationCoordinator>((ref) {
      final router = ref.read(routerProvider);
      final messaging = FirebasePushMessagingGateway.create();
      final coordinator = PushNotificationCoordinator(
        messaging: messaging,
        devices: ApiPushDeviceRepository(),
        currentPlatform: messaging.platform,
        onSyncConversation: (conversationId) => ref
            .read(messageNotifierProvider.notifier)
            .loadMessages(conversationId),
        onShowForegroundNotification: (conversationId, title, body) {
          final messenger = rootScaffoldMessengerKey.currentState;
          if (messenger == null) return;
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text('$title: $body'),
                action: SnackBarAction(
                  label: 'Open',
                  onPressed: () => router.go(
                    '/conversations/${Uri.encodeComponent(conversationId)}',
                  ),
                ),
              ),
            );
        },
        onNavigateToConversation: (conversationId) {
          router.go('/conversations/${Uri.encodeComponent(conversationId)}');
        },
      );

      ref.listen(authNotifierProvider, (previous, next) {
        unawaited(coordinator.onAuthenticationChanged(next.user?.id));
      });
      unawaited(() async {
        await coordinator.initialize();
        if (ref.mounted) {
          await coordinator.onAuthenticationChanged(
            ref.read(authNotifierProvider).user?.id,
          );
        }
      }());
      ref.onDispose(() => unawaited(coordinator.dispose()));
      return coordinator;
    });
