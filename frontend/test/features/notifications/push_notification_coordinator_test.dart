import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/notifications/application/push_notification_coordinator.dart';

void main() {
  group('PushNotificationCoordinator', () {
    test(
      'registers refreshed tokens and stops registration after logout',
      () async {
        final messaging = _FakePushMessagingGateway()..token = 'token-1';
        final repository = _FakePushDeviceRepository();
        final coordinator = _coordinator(messaging, repository);
        addTearDown(coordinator.dispose);

        await coordinator.initialize();
        await coordinator.onAuthenticationChanged('user-1');
        messaging.emitTokenRefresh('token-2');
        await repository.tokenTwoRegistered;
        await coordinator.onAuthenticationChanged('user-2');
        await coordinator.onAuthenticationChanged(null);
        messaging.emitTokenRefresh('token-3');

        expect(repository.registeredTokens, ['token-1', 'token-2', 'token-2']);
        expect(repository.unregisteredTokens, ['token-1']);
      },
    );

    test('foreground notifications synchronize without navigating', () async {
      final messaging = _FakePushMessagingGateway();
      final repository = _FakePushDeviceRepository();
      final actions = <String>[];
      final notificationShown = Completer<void>();
      final coordinator = _coordinator(
        messaging,
        repository,
        onSyncConversation: (id) async => actions.add('sync:$id'),
        onShowForegroundNotification: (id, title, body) {
          actions.add('notice:$id:$title:$body');
          if (!notificationShown.isCompleted) notificationShown.complete();
        },
        onNavigateToConversation: (id) => actions.add('navigate:$id'),
      );
      addTearDown(coordinator.dispose);

      await coordinator.initialize();
      await coordinator.onAuthenticationChanged('user-1');
      messaging.emitForeground(_payload());
      await notificationShown.future;

      expect(actions, [
        'sync:conversation-1',
        'notice:conversation-1:PulseChat:You have a new message.',
      ]);
    });

    test('does not request or register a token when notification permission is denied', () async {
      final messaging = _FakePushMessagingGateway()
        ..token = 'token-1'
        ..permissionGranted = false;
      final repository = _FakePushDeviceRepository();
      final coordinator = _coordinator(messaging, repository);
      addTearDown(coordinator.dispose);

      await coordinator.initialize();
      await coordinator.onAuthenticationChanged('user-1');

      expect(messaging.tokenRequests, 0);
      expect(repository.registeredTokens, isEmpty);
    });

    test(
      'notification tap waits for auth then syncs before navigation',
      () async {
        final messaging = _FakePushMessagingGateway()
          ..initialMessage = _payload();
        final repository = _FakePushDeviceRepository();
        final actions = <String>[];
        final secondTapHandled = Completer<void>();
        final coordinator = _coordinator(
          messaging,
          repository,
          onSyncConversation: (id) async => actions.add('sync:$id'),
          onNavigateToConversation: (id) {
            actions.add('navigate:$id');
            if (id == 'conversation-2' && !secondTapHandled.isCompleted) {
              secondTapHandled.complete();
            }
          },
        );
        addTearDown(coordinator.dispose);

        await coordinator.initialize();
        expect(actions, isEmpty);

        await coordinator.onAuthenticationChanged('user-1');

        expect(actions, ['sync:conversation-1', 'navigate:conversation-1']);

        messaging.emitTap(
          const PushNotificationPayload(
            conversationId: 'conversation-2',
            messageId: 'message-2',
            sequence: '5',
          ),
        );
        await secondTapHandled.future;
        expect(actions.skip(2), [
          'sync:conversation-2',
          'navigate:conversation-2',
        ]);
      },
    );

    test('ignores malformed notification payloads', () async {
      final messaging = _FakePushMessagingGateway();
      final repository = _FakePushDeviceRepository();
      final actions = <String>[];
      final coordinator = _coordinator(
        messaging,
        repository,
        onSyncConversation: (id) async => actions.add('sync:$id'),
        onNavigateToConversation: (id) => actions.add('navigate:$id'),
      );
      addTearDown(coordinator.dispose);

      await coordinator.initialize();
      await coordinator.onAuthenticationChanged('user-1');
      await coordinator.handleNotificationTap(null);
      await coordinator.handleForegroundMessage(
        const PushNotificationPayload(
          conversationId: '',
          messageId: '',
          sequence: '',
        ),
      );

      expect(actions, isEmpty);
    });

    test('releases the device registration when the device logs out', () async {
      final messaging = _FakePushMessagingGateway()..token = 'token-1';
      final repository = _FakePushDeviceRepository();
      final coordinator = _coordinator(messaging, repository);
      addTearDown(coordinator.dispose);

      await coordinator.initialize();
      await coordinator.onAuthenticationChanged('user-1');
      expect(repository.registeredTokens, ['token-1']);

      await coordinator.unregisterCurrentDevice();

      expect(repository.unregisteredTokens, ['token-1']);
    });

    test('a failing unregistration never breaks the logout', () async {
      final messaging = _FakePushMessagingGateway()..token = 'token-1';
      final repository = _FakePushDeviceRepository()..failUnregister = true;
      final coordinator = _coordinator(messaging, repository);
      addTearDown(coordinator.dispose);

      await coordinator.initialize();
      await coordinator.onAuthenticationChanged('user-1');

      await coordinator.unregisterCurrentDevice();

      expect(repository.unregisterAttempts, 1);
    });

    test(
      'a logout without a registered token does not call the backend',
      () async {
        final messaging = _FakePushMessagingGateway();
        final repository = _FakePushDeviceRepository();
        final coordinator = _coordinator(messaging, repository);
        addTearDown(coordinator.dispose);

        await coordinator.initialize();
        await coordinator.unregisterCurrentDevice();

        expect(repository.unregisteredTokens, isEmpty);
      },
    );
  });
}

PushNotificationCoordinator _coordinator(
  _FakePushMessagingGateway messaging,
  _FakePushDeviceRepository repository, {
  Future<void> Function(String conversationId)? onSyncConversation,
  void Function(String conversationId, String title, String body)?
  onShowForegroundNotification,
  void Function(String conversationId)? onNavigateToConversation,
}) => PushNotificationCoordinator(
  messaging: messaging,
  devices: repository,
  currentPlatform: 'android',
  onSyncConversation: onSyncConversation ?? (_) async {},
  onShowForegroundNotification: onShowForegroundNotification ?? (_, _, _) {},
  onNavigateToConversation: onNavigateToConversation ?? (_) {},
);

PushNotificationPayload _payload() => const PushNotificationPayload(
  conversationId: 'conversation-1',
  messageId: 'message-1',
  sequence: '4',
  title: 'PulseChat',
  body: 'You have a new message.',
);

class _FakePushMessagingGateway implements PushMessagingGateway {
  @override
  final String platform = 'android';

  @override
  final bool isAvailable = true;

  String? token;
  bool permissionGranted = true;
  int tokenRequests = 0;
  PushNotificationPayload? initialMessage;
  final _tokenRefreshes = StreamController<String>.broadcast();
  final _foregroundMessages =
      StreamController<PushNotificationPayload>.broadcast();
  final _notificationTaps =
      StreamController<PushNotificationPayload>.broadcast();

  void emitTokenRefresh(String value) {
    token = value;
    _tokenRefreshes.add(value);
  }

  void emitForeground(PushNotificationPayload message) {
    _foregroundMessages.add(message);
  }

  void emitTap(PushNotificationPayload message) {
    _notificationTaps.add(message);
  }

  @override
  Stream<String> get tokenRefreshes => _tokenRefreshes.stream;

  @override
  Stream<PushNotificationPayload> get foregroundMessages =>
      _foregroundMessages.stream;

  @override
  Stream<PushNotificationPayload> get notificationTaps =>
      _notificationTaps.stream;

  @override
  Future<String?> getToken() async {
    tokenRequests++;
    return token;
  }

  @override
  Future<bool> requestPermission() async => permissionGranted;

  @override
  Future<PushNotificationPayload?> getInitialMessage() async => initialMessage;

  @override
  Future<void> dispose() async {
    await _tokenRefreshes.close();
    await _foregroundMessages.close();
    await _notificationTaps.close();
  }
}

class _FakePushDeviceRepository implements PushDeviceRepository {
  final List<String> registeredTokens = [];
  final List<String> unregisteredTokens = [];
  final _tokenTwoRegistered = Completer<void>();
  bool failUnregister = false;
  int unregisterAttempts = 0;

  Future<void> get tokenTwoRegistered => _tokenTwoRegistered.future;

  @override
  Future<void> register({
    required String token,
    required String platform,
  }) async {
    registeredTokens.add(token);
    if (token == 'token-2' && !_tokenTwoRegistered.isCompleted) {
      _tokenTwoRegistered.complete();
    }
  }

  @override
  Future<void> unregister({required String token}) async {
    unregisterAttempts++;
    if (failUnregister) {
      throw StateError('unregistration failed');
    }
    unregisteredTokens.add(token);
  }
}
