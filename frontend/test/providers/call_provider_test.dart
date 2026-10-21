import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:pulsechat/core/presence/presence_provider.dart';
import 'package:pulsechat/features/call/data/call_service.dart';
import 'package:pulsechat/features/call/domain/models/call_state.dart';
import 'package:pulsechat/features/call/presentation/providers/call_provider.dart';
import 'package:pulsechat/features/call/presentation/screens/call_screen.dart';
import 'package:pulsechat/features/conversation/data/ws_service.dart';

void main() {
  group('CallNotifier peer connection lifecycle', () {
    test(
      'moves from connecting to active only when peer connection connects',
      () {
        final service = _FakeCallService();
        final container = _createContainer(service);
        addTearDown(container.dispose);

        expect(container.read(callProvider).status, CallStatus.connecting);

        service.emitConnectionState(
          RTCPeerConnectionState.RTCPeerConnectionStateConnected,
        );

        expect(container.read(callProvider).status, CallStatus.active);
      },
    );

    test(
      'remote stream attaches before connection without activating call',
      () {
        final service = _FakeCallService();
        final remoteRenderer = _FakeVideoRenderer();
        final container = _createContainer(
          service,
          remoteRenderer: remoteRenderer,
        );
        addTearDown(container.dispose);
        final remoteStream = _FakeMediaStream();

        service.emitRemoteStream(remoteStream);

        expect(remoteRenderer.srcObject, same(remoteStream));
        expect(container.read(callProvider).status, CallStatus.connecting);

        service.emitConnectionState(
          RTCPeerConnectionState.RTCPeerConnectionStateConnected,
        );

        expect(container.read(callProvider).status, CallStatus.active);
      },
    );

    test('incoming calls start the alert once and duplicate invites do not restart it', () {
      final service = _FakeCallService();
      final alertController = _FakeAlertController();
      final container = _createContainer(
        service,
        initialState: const CallState(),
        alertController: alertController,
      );
      addTearDown(container.dispose);
      final notifier = container.read(callProvider.notifier);

      _emitIncomingCall(notifier);
      _emitIncomingCall(notifier);

      expect(alertController.startCalls, 1);
      expect(alertController.isActive, isTrue);
    });

    test('local accept stops the incoming-call alert immediately', () async {
      final alertController = _FakeAlertController();
      final container = _createContainer(
        _FakeCallService(),
        initialState: const CallState(),
        alertController: alertController,
      );
      addTearDown(container.dispose);
      final notifier = container.read(callProvider.notifier);
      _emitIncomingCall(notifier);

      final accepting = notifier.acceptCall();

      expect(alertController.isActive, isFalse);
      expect(container.read(callProvider).status, CallStatus.connecting);
      await accepting;
    });

    test('local decline stops the incoming-call alert', () {
      final service = _FakeCallService();
      final alertController = _FakeAlertController();
      final container = _createContainer(
        service,
        initialState: const CallState(),
        alertController: alertController,
      );
      addTearDown(container.dispose);
      final notifier = container.read(callProvider.notifier);
      _emitIncomingCall(notifier);

      notifier.rejectCall();

      expect(alertController.isActive, isFalse);
      expect(container.read(callProvider).status, CallStatus.ended);
      expect(service.rejectCallCount, 1);
    });

    test('local end stops the incoming-call alert', () {
      final service = _FakeCallService();
      final alertController = _FakeAlertController();
      final container = _createContainer(
        service,
        initialState: const CallState(),
        alertController: alertController,
      );
      addTearDown(container.dispose);
      final notifier = container.read(callProvider.notifier);
      _emitIncomingCall(notifier);

      notifier.endCall();

      expect(alertController.isActive, isFalse);
      expect(container.read(callProvider).status, CallStatus.ended);
      expect(service.endCallCount, 1);
    });

    test(
      'remote cancellation, timeout and errors stop the alert idempotently',
      () {
        final terminalEvents = [
          ('call.ended', 'cancelled', CallStatus.ended),
          ('call.rejected', 'rejected', CallStatus.ended),
          ('call.unavailable', 'no_answer', CallStatus.error),
          ('call.error', 'signaling_error', CallStatus.error),
        ];

        for (final (type, reason, expectedStatus) in terminalEvents) {
          final alertController = _FakeAlertController();
          final container = _createContainer(
            _FakeCallService(),
            initialState: const CallState(),
            alertController: alertController,
          );
          final notifier = container.read(callProvider.notifier);
          _emitIncomingCall(notifier);
          final terminalEvent = type == 'call.error'
              ? {
                  'type': type,
                  'payload': {
                    'call_id': 'incoming-call-1',
                    'conversation_id': 'conversation-9',
                    'detail': reason,
                    'state_version': 2,
                  },
                }
              : {
                  'type': type,
                  'payload': {
                    'call_id': 'incoming-call-1',
                    'conversation_id': 'conversation-9',
                    'reason': reason,
                    'state_version': 2,
                  },
                };

          notifier.handleWsEventForTesting(terminalEvent);
          notifier.handleWsEventForTesting(terminalEvent);

          expect(container.read(callProvider).status, expectedStatus);
          expect(alertController.isActive, isFalse);
          expect(alertController.stopCalls, 1);
          container.dispose();
        }
      },
    );

    test('provider disposal releases an active incoming-call alert', () {
      final alertController = _FakeAlertController();
      final container = _createContainer(
        _FakeCallService(),
        initialState: const CallState(),
        alertController: alertController,
      );
      _emitIncomingCall(container.read(callProvider.notifier));

      container.dispose();

      expect(alertController.isActive, isFalse);
      expect(alertController.disposeCalls, 1);
    });

    test('terminal event stops an incoming-call alert', () {
      final alertController = _FakeAlertController();
      final container = _createContainer(
        _FakeCallService(),
        initialState: const CallState(),
        alertController: alertController,
      );
      addTearDown(container.dispose);
      final notifier = container.read(callProvider.notifier);
      _emitIncomingCall(notifier);

      notifier.handleWsEventForTesting({
        'type': 'call.ended',
        'payload': {
          'call_id': 'incoming-call-1',
          'conversation_id': 'conversation-9',
          'reason': 'cancelled',
          'state_version': 2,
        },
      });

      expect(alertController.isActive, isFalse);
      expect(alertController.stopCalls, 1);
    });

    test('peer connection failure enters error and cleans up media', () {
      final service = _FakeCallService();
      final container = _createContainer(service);
      addTearDown(container.dispose);

      service.emitConnectionState(
        RTCPeerConnectionState.RTCPeerConnectionStateFailed,
      );

      final state = container.read(callProvider);
      expect(state.status, CallStatus.error);
      expect(
        state.errorMessage,
        'Peer connection failed. Check the network and TURN configuration.',
      );
      expect(service.cleanupCalled, isTrue);
    });

    test(
      'failed outgoing peer setup ends the server call immediately',
      () async {
        final service = _FakeCallService()..failInitiation = true;
        final container = _createContainer(
          service,
          initialState: const CallState(),
        );
        addTearDown(container.dispose);

        await container
            .read(callProvider.notifier)
            .initiateCall(
              conversationId: 'conversation-1',
              targetUserId: 'peer-2',
              targetUserName: 'Bob',
              isVideo: false,
            );

        final state = container.read(callProvider);
        expect(state.status, CallStatus.error);
        expect(state.callId, 'call-1');
        expect(service.endCallCount, 1);
        expect(service.endReason, 'setup_failed');
      },
    );

    test(
      'disconnected signaling cannot leave an outgoing call stuck calling',
      () async {
        final service = _FakeCallService()..signalingConnected = false;
        final container = _createContainer(
          service,
          initialState: const CallState(),
        );
        addTearDown(container.dispose);

        await container
            .read(callProvider.notifier)
            .initiateCall(
              conversationId: 'conversation-1',
              targetUserId: 'peer-2',
              targetUserName: 'Bob',
              isVideo: false,
            );

        final state = container.read(callProvider);
        expect(state.status, CallStatus.error);
        expect(state.errorMessage, 'Call signaling is not connected.');
        expect(service.initiateCallCount, 0);
      },
    );

    test('temporary peer disconnect enters reconnecting and can recover', () {
      final service = _FakeCallService();
      final container = _createContainer(
        service,
        initialState: const CallState(
          status: CallStatus.active,
          callId: 'call-1',
          conversationId: 'conversation-1',
        ),
      );
      addTearDown(container.dispose);

      service.emitConnectionState(
        RTCPeerConnectionState.RTCPeerConnectionStateDisconnected,
      );
      expect(container.read(callProvider).status, CallStatus.reconnecting);

      service.emitConnectionState(
        RTCPeerConnectionState.RTCPeerConnectionStateConnected,
      );
      expect(container.read(callProvider).status, CallStatus.active);
    });

    testWidgets('45-minute warning is visible without ending the call', (
      tester,
    ) async {
      final service = _FakeCallService();
      final container = _createContainer(
        service,
        initialState: const CallState(
          status: CallStatus.active,
          callId: 'call-1',
          conversationId: 'conversation-1',
          durationSeconds: 2700,
        ),
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: CallScreen(conversationId: 'conversation-1'),
          ),
        ),
      );

      expect(
        find.text(
          'This call has reached 45 minutes. It will stay connected until someone ends it.',
        ),
        findsOneWidget,
      );
      expect(container.read(callProvider).status, CallStatus.active);
    });

    testWidgets('reconnecting state is visible on the call screen', (
      tester,
    ) async {
      final service = _FakeCallService();
      final container = _createContainer(
        service,
        initialState: const CallState(
          status: CallStatus.reconnecting,
          callId: 'call-1',
          conversationId: 'conversation-1',
        ),
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: CallScreen(conversationId: 'conversation-1'),
          ),
        ),
      );

      expect(find.text('Reconnecting...'), findsOneWidget);
    });

    test('call termination stays ended and releases renderer media', () {
      final service = _FakeCallService();
      final remoteRenderer = _FakeVideoRenderer()
        ..srcObject = _FakeMediaStream();
      final container = _createContainer(
        service,
        remoteRenderer: remoteRenderer,
        initialState: const CallState(
          status: CallStatus.active,
          callId: 'call-1',
          conversationId: 'conversation-1',
        ),
      );
      addTearDown(container.dispose);

      container.read(callProvider.notifier).endCall();

      expect(container.read(callProvider).status, CallStatus.ended);
      expect(remoteRenderer.srcObject, isNull);
      expect(service.cleanupCalled, isTrue);
    });

    test('call activity marks the peer in-call and restores online on end', () {
      final service = _FakeCallService();
      final container = _createContainer(
        service,
        initialState: const CallState(),
        alertController: _FakeAlertController(),
      );
      addTearDown(container.dispose);
      final notifier = container.read(callProvider.notifier);

      _emitIncomingCall(notifier);
      expect(
        container.read(presenceProvider).statusFor('peer-9'),
        PresenceStatus.inCall,
      );

      notifier.rejectCall();
      expect(
        container.read(presenceProvider).statusFor('peer-9'),
        PresenceStatus.online,
      );
    });

    test('offline peers report a plain-language unavailable message', () {
      final container = _createContainer(
        _FakeCallService(),
        initialState: const CallState(),
        alertController: _FakeAlertController(),
      );
      addTearDown(container.dispose);
      final notifier = container.read(callProvider.notifier);
      _emitIncomingCall(notifier);

      notifier.handleWsEventForTesting({
        'type': 'call.unavailable',
        'payload': {
          'call_id': 'incoming-call-1',
          'conversation_id': 'conversation-9',
          'reason': 'offline',
          'state_version': 2,
        },
      });

      expect(container.read(callProvider).status, CallStatus.error);
      expect(container.read(callProvider).errorMessage, 'User is offline');
    });

    test('a failed call to an offline peer keeps them offline', () async {
      final service = _FakeCallService()..failInitiation = true;
      final container = _createContainer(
        service,
        initialState: const CallState(),
      );
      addTearDown(container.dispose);

      await container
          .read(callProvider.notifier)
          .initiateCall(
            conversationId: 'conversation-1',
            targetUserId: 'peer-2',
            targetUserName: 'Bob',
            isVideo: false,
          );

      expect(container.read(callProvider).status, CallStatus.error);
      // The peer was never flagged in-call, so teardown must not invent
      // an "online" state for a user the server reported offline.
      expect(
        container.read(presenceProvider).statusFor('peer-2'),
        PresenceStatus.offline,
      );
    });

    test('a finished call resets to idle without re-signalling', () {
      final service = _FakeCallService();
      final container = _createContainer(
        service,
        initialState: const CallState(
          status: CallStatus.error,
          callId: 'call-1',
          conversationId: 'conversation-1',
          peerId: 'peer-2',
          errorMessage: 'User is offline',
        ),
      );
      addTearDown(container.dispose);
      final notifier = container.read(callProvider.notifier);

      // endCall is a no-op for an already-finished call...
      notifier.endCall();
      expect(container.read(callProvider).status, CallStatus.error);
      expect(service.endCallCount, 0);

      // ...but the screen's dismissal path returns to a clean idle state.
      notifier.resetCallState();
      expect(container.read(callProvider).isIdle, isTrue);
    });
  });
}

ProviderContainer _createContainer(
  _FakeCallService service, {
  RTCVideoRenderer? remoteRenderer,
  CallState initialState = const CallState(
    status: CallStatus.connecting,
    callId: 'call-1',
    conversationId: 'conversation-1',
  ),
  _FakeAlertController? alertController,
}) {
  final container = ProviderContainer(
    overrides: [
      callProvider.overrideWith(
        () => CallNotifier.forTesting(
          callService: service,
          localRenderer: _FakeVideoRenderer(),
          remoteRenderer: remoteRenderer ?? _FakeVideoRenderer(),
          initialState: initialState,
          alertController: alertController ?? _FakeAlertController(),
        ),
      ),
    ],
  );
  container.listen(callProvider, (_, _) {});
  return container;
}

void _emitIncomingCall(CallNotifier notifier) {
  notifier.handleWsEventForTesting({
    'type': 'call.initiated',
    'payload': {
      'call_id': 'incoming-call-1',
      'conversation_id': 'conversation-9',
      'caller_id': 'peer-9',
      'caller_name': 'Alice',
      'is_video': false,
      'state_version': 1,
    },
  });
}

class _FakeCallService extends CallService {
  _FakeCallService()
    : super(WsService('http://localhost', 'test-token'), iceServers: const []);

  @override
  bool get isSignalingConnected => signalingConnected;

  bool cleanupCalled = false;
  bool failInitiation = false;
  bool signalingConnected = true;
  int initiateCallCount = 0;
  int endCallCount = 0;
  int rejectCallCount = 0;
  int acceptCallCount = 0;
  String? endReason;

  @override
  Future<bool> requestPermissions({required bool isVideo}) async => true;

  @override
  Future<MediaStream> openLocalMedia({required bool isVideo}) async =>
      _FakeMediaStream();

  @override
  Future<String?> initiateCall({
    required String conversationId,
    required String targetUserId,
    required bool isVideo,
    void Function(String callId)? onCallId,
  }) async {
    initiateCallCount++;
    onCallId?.call('call-1');
    return failInitiation ? null : 'call-1';
  }

  void emitConnectionState(RTCPeerConnectionState state) {
    onConnectionState?.call(state);
  }

  void emitRemoteStream(MediaStream stream) {
    onRemoteStream?.call(stream);
  }

  @override
  Future<void> cleanupCall() async {
    cleanupCalled = true;
  }

  @override
  void sendAccept({required String callId, required String conversationId}) {
    acceptCallCount++;
  }

  @override
  void rejectCall({
    required String callId,
    required String conversationId,
    String reason = 'rejected',
  }) {
    rejectCallCount++;
  }

  @override
  void endCall({
    required String callId,
    required String conversationId,
    String reason = 'hung_up',
  }) {
    endCallCount++;
    endReason = reason;
  }
}

class _FakeAlertController implements CallAlertController {
  int startCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;
  bool isActive = false;

  @override
  void startIncomingCall({required String callId, required bool isVideo}) {
    if (isActive) return;
    startCalls++;
    isActive = true;
  }

  @override
  void stopIncomingCall() {
    if (!isActive) return;
    stopCalls++;
    isActive = false;
  }

  @override
  void dispose() {
    disposeCalls++;
    stopIncomingCall();
  }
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

class _FakeMediaStream extends Fake implements MediaStream {}
