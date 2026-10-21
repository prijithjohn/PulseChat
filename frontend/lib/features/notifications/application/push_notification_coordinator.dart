import 'dart:async';

class PushNotificationPayload {
  const PushNotificationPayload({
    required this.conversationId,
    required this.messageId,
    required this.sequence,
    this.title,
    this.body,
  });

  final String conversationId;
  final String messageId;
  final String sequence;
  final String? title;
  final String? body;

  bool get isValid => conversationId.isNotEmpty && messageId.isNotEmpty;
}

abstract interface class PushMessagingGateway {
  bool get isAvailable;

  String get platform;

  Future<bool> requestPermission();

  Future<String?> getToken();

  Stream<String> get tokenRefreshes;

  Stream<PushNotificationPayload> get foregroundMessages;

  Stream<PushNotificationPayload> get notificationTaps;

  Future<PushNotificationPayload?> getInitialMessage();

  Future<void> dispose();
}

abstract interface class PushDeviceRepository {
  Future<void> register({required String token, required String platform});

  Future<void> unregister({required String token});
}

class PushNotificationCoordinator {
  PushNotificationCoordinator({
    required this.messaging,
    required this.devices,
    required this.currentPlatform,
    required this.onSyncConversation,
    required this.onShowForegroundNotification,
    required this.onNavigateToConversation,
  });

  final PushMessagingGateway messaging;
  final PushDeviceRepository devices;
  final String currentPlatform;
  final Future<void> Function(String conversationId) onSyncConversation;
  final void Function(String conversationId, String title, String body)
  onShowForegroundNotification;
  final void Function(String conversationId) onNavigateToConversation;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  String? _authenticatedUserId;
  String? _currentToken;
  String? _registeredToken;
  String? _registeredUserId;
  String? _pendingConversationId;
  bool _initialized = false;
  bool _disposed = false;

  Future<void> initialize() async {
    if (_initialized || _disposed || !messaging.isAvailable) return;
    _initialized = true;
    _subscriptions.add(
      messaging.tokenRefreshes.listen(
        (token) => unawaited(handleTokenRefresh(token)),
        onError: (_) {},
      ),
    );
    _subscriptions.add(
      messaging.foregroundMessages.listen(
        (message) => unawaited(handleForegroundMessage(message)),
        onError: (_) {},
      ),
    );
    _subscriptions.add(
      messaging.notificationTaps.listen(
        (message) => unawaited(handleNotificationTap(message)),
        onError: (_) {},
      ),
    );

    try {
      await handleNotificationTap(await messaging.getInitialMessage());
    } catch (_) {
      // Authentication and message sync remain available if FCM startup fails.
    }
  }

  Future<void> onAuthenticationChanged(String? userId) async {
    if (_disposed || !messaging.isAvailable) return;
    if (userId == null || userId.isEmpty) {
      _authenticatedUserId = null;
      _registeredToken = null;
      _registeredUserId = null;
      return;
    }

    _authenticatedUserId = userId;
    try {
      final permissionGranted = await messaging.requestPermission();
      if (!permissionGranted) {
        await _drainPendingNavigation(userId);
        return;
      }
      final token = _currentToken ?? await messaging.getToken();
      if (_disposed || _authenticatedUserId != userId) return;
      if (token != null && token.isNotEmpty) {
        await _registerToken(token, userId);
      }
    } catch (_) {
      // Push setup is optional and must not block authentication.
    }
    await _drainPendingNavigation(userId);
  }

  Future<void> handleTokenRefresh(String token) async {
    if (_disposed || token.isEmpty) return;
    final userId = _authenticatedUserId;
    final previousToken = _registeredToken;
    final previousUserId = _registeredUserId;
    _currentToken = token;
    if (userId == null) return;

    if (previousToken != null &&
        previousToken != token &&
        previousUserId == userId) {
      try {
        await devices.unregister(token: previousToken);
      } catch (_) {}
    }
    if (_authenticatedUserId != userId || _disposed) return;
    await _registerToken(token, userId);
  }

  Future<void> handleForegroundMessage(PushNotificationPayload message) async {
    if (_disposed || _authenticatedUserId == null || !message.isValid) {
      return;
    }
    try {
      await onSyncConversation(message.conversationId);
    } catch (_) {
      // The conversation screen retries authoritative synchronization on entry.
    }
    onShowForegroundNotification(
      message.conversationId,
      message.title ?? 'PulseChat',
      message.body ?? 'You have a new message.',
    );
  }

  Future<void> handleNotificationTap(PushNotificationPayload? message) async {
    if (_disposed || message == null || !message.isValid) return;
    final userId = _authenticatedUserId;
    if (userId == null) {
      _pendingConversationId = message.conversationId;
      return;
    }
    await _syncAndNavigate(message.conversationId);
  }

  Future<void> _registerToken(String token, String userId) async {
    try {
      await devices.register(token: token, platform: currentPlatform);
      if (_authenticatedUserId == userId && !_disposed) {
        _currentToken = token;
        _registeredToken = token;
        _registeredUserId = userId;
      }
    } catch (_) {
      // A later authentication or token refresh retries registration.
    }
  }

  Future<void> _drainPendingNavigation(String userId) async {
    final conversationId = _pendingConversationId;
    if (conversationId == null || _authenticatedUserId != userId || _disposed) {
      return;
    }
    _pendingConversationId = null;
    await _syncAndNavigate(conversationId);
  }

  Future<void> _syncAndNavigate(String conversationId) async {
    try {
      await onSyncConversation(conversationId);
    } catch (_) {
      // Navigation still opens the conversation, whose screen performs its own sync.
    }
    if (!_disposed && _authenticatedUserId != null) {
      onNavigateToConversation(conversationId);
    }
  }

  /// Releases the device registration of this device (logout).
  ///
  /// Best effort: the backend also disables the registration of a session
  /// when it is revoked, so a failed call never leaves a stale registration.
  Future<void> unregisterCurrentDevice() async {
    final token = _currentToken ?? _registeredToken;
    if (token == null || token.isEmpty) return;
    try {
      await devices.unregister(token: token);
      _registeredToken = null;
    } catch (_) {
      // Ignored on purpose — logout must never fail because of this.
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await messaging.dispose();
  }
}
