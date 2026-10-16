import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../../../core/config/firebase_client_options.dart';
import '../application/push_notification_coordinator.dart';

@pragma('vm:entry-point')
Future<void> pulseChatFirebaseBackgroundHandler(RemoteMessage message) async {
  final options = FirebaseClientOptions.current;
  if (options == null) return;
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(options: options);
  }
}

class FirebasePushMessagingGateway implements PushMessagingGateway {
  FirebasePushMessagingGateway._(this._messaging, this.platform);

  static bool _initialized = false;

  final FirebaseMessaging _messaging;
  @override
  final String platform;

  static Future<void> initializeFirebase() async {
    final options = FirebaseClientOptions.current;
    if (options == null || kIsWeb) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: options);
      }
      FirebaseMessaging.onBackgroundMessage(pulseChatFirebaseBackgroundHandler);
      _initialized = true;
    } catch (error) {
      debugPrint(
        'Firebase messaging initialization failed (${error.runtimeType}).',
      );
    }
  }

  static PushMessagingGateway create() {
    if (!_initialized || kIsWeb) {
      return const _UnavailablePushMessagingGateway();
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return FirebasePushMessagingGateway._(
        FirebaseMessaging.instance,
        'android',
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return FirebasePushMessagingGateway._(FirebaseMessaging.instance, 'ios');
    }
    return const _UnavailablePushMessagingGateway();
  }

  @override
  bool get isAvailable => _initialized;

  @override
  Future<bool> requestPermission() async {
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  @override
  Future<String?> getToken() => _messaging.getToken();

  @override
  Stream<String> get tokenRefreshes => _messaging.onTokenRefresh;

  @override
  Stream<PushNotificationPayload> get foregroundMessages =>
      _payloads(FirebaseMessaging.onMessage);

  @override
  Stream<PushNotificationPayload> get notificationTaps =>
      _payloads(FirebaseMessaging.onMessageOpenedApp);

  @override
  Future<PushNotificationPayload?> getInitialMessage() async {
    final message = await _messaging.getInitialMessage();
    return message == null ? null : _payload(message);
  }

  @override
  Future<void> dispose() async {}

  static Stream<PushNotificationPayload> _payloads(
    Stream<RemoteMessage> messages,
  ) => messages.map(_payload);

  static PushNotificationPayload _payload(RemoteMessage message) {
    final data = message.data;
    return PushNotificationPayload(
      conversationId: data['conversation_id']?.toString() ?? '',
      messageId: data['message_id']?.toString() ?? '',
      sequence: data['sequence']?.toString() ?? '',
      title: message.notification?.title,
      body: message.notification?.body,
    );
  }
}

class _UnavailablePushMessagingGateway implements PushMessagingGateway {
  const _UnavailablePushMessagingGateway();

  @override
  bool get isAvailable => false;

  @override
  String get platform => 'unsupported';

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<String?> getToken() async => null;

  @override
  Stream<String> get tokenRefreshes => const Stream<String>.empty();

  @override
  Stream<PushNotificationPayload> get foregroundMessages =>
      const Stream<PushNotificationPayload>.empty();

  @override
  Stream<PushNotificationPayload> get notificationTaps =>
      const Stream<PushNotificationPayload>.empty();

  @override
  Future<PushNotificationPayload?> getInitialMessage() async => null;

  @override
  Future<void> dispose() async {}
}
