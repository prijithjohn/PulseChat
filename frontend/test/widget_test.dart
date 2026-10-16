import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pulsechat/features/call/data/call_service.dart';
import 'package:pulsechat/features/call/domain/models/call_state.dart';
import 'package:pulsechat/features/call/presentation/providers/call_provider.dart';
import 'package:pulsechat/features/call/presentation/screens/incoming_call_screen.dart';
import 'package:pulsechat/features/auth/data/auth_repository.dart';
import 'package:pulsechat/features/auth/domain/models/user_model.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/conversation/data/ws_service.dart';
import 'package:pulsechat/core/routing/app_router.dart';
import 'package:pulsechat/main.dart';

void main() {
  testWidgets('PulseChatApp launches and displays Welcome screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(_LoggedOutRepository()),
        ],
        child: const PulseChatApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Verify that the welcome screen branding is rendered.
    expect(find.text('PulseChat'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
  });

  testWidgets(
    'signaling starts after authentication and incoming call routes',
    (WidgetTester tester) async {
      final router = GoRouter(
        initialLocation: '/outside',
        routes: [
          GoRoute(
            path: '/outside',
            builder: (context, state) =>
                const Scaffold(body: Center(child: Text('Non-chat screen'))),
          ),
          GoRoute(
            path: '/incoming-call',
            builder: (context, state) => const IncomingCallScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);
      var callProviderBuildCount = 0;
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_LoggedOutRepository()),
          routerProvider.overrideWithValue(router),
          callProvider.overrideWith(() {
            callProviderBuildCount++;
            return CallNotifier.forTesting(
              callService: CallService(
                WsService('http://localhost', 'test-token'),
                iceServers: const [],
              ),
              localRenderer: _FakeVideoRenderer(),
              remoteRenderer: _FakeVideoRenderer(),
              initialState: const CallState(),
              alertController: _FakeAlertController(),
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const PulseChatApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Non-chat screen'), findsOneWidget);
      expect(callProviderBuildCount, 0);

      container
          .read(authNotifierProvider.notifier)
          .setUser(
            UserModel(
              id: 'authenticated-user',
              name: 'Authenticated User',
              email: 'authenticated@example.test',
              phone: '+15555550123',
              isVerified: true,
              isActive: true,
              createdAt: DateTime(2026),
            ),
          );
      await tester.pumpAndSettle();
      expect(callProviderBuildCount, 1);

      final notifier = container.read(callProvider.notifier);
      notifier.handleWsEventForTesting({
        'type': 'call.initiated',
        'payload': {
          'call_id': 'navigation-call-1',
          'conversation_id': 'conversation-9',
          'caller_id': 'peer-9',
          'caller_name': 'Alice',
          'is_video': false,
          'state_version': 1,
        },
      });
      await tester.pumpAndSettle();

      expect(find.text('Incoming Voice Call...'), findsOneWidget);
      expect(find.text('Alice'), findsOneWidget);

      notifier.handleWsEventForTesting({
        'type': 'call.unavailable',
        'payload': {
          'call_id': 'navigation-call-1',
          'conversation_id': 'conversation-9',
          'reason': 'no_answer',
          'state_version': 2,
        },
      });
      await tester.pumpAndSettle();

      expect(find.text('Incoming Voice Call...'), findsNothing);
      expect(find.text('Non-chat screen'), findsOneWidget);
    },
  );
}

class _LoggedOutRepository extends AuthRepository {
  _LoggedOutRepository() : super(dio: Dio());

  @override
  Future<UserModel?> getMe() async => null;
}

class _FakeAlertController implements CallAlertController {
  @override
  void startIncomingCall({required String callId, required bool isVideo}) {}

  @override
  void stopIncomingCall() {}

  @override
  void dispose() {}
}

class _FakeVideoRenderer extends Fake implements RTCVideoRenderer {
  MediaStream? _srcObject;

  @override
  MediaStream? get srcObject => _srcObject;

  @override
  set srcObject(MediaStream? stream) => _srcObject = stream;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> dispose() async {}
}
