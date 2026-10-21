import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/presence/presence_provider.dart';
import '../../../../core/storage/token_storage.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../conversation/data/ws_service.dart';
import '../../data/call_service.dart';
import '../../domain/models/call_state.dart';

abstract interface class CallAlertController {
  void startIncomingCall({required String callId, required bool isVideo});
  void stopIncomingCall();
  void dispose();
}

class SystemCallAlertController implements CallAlertController {
  Timer? _ringToneTimer;
  String? _activeCallId;
  bool _disposed = false;

  @override
  void startIncomingCall({required String callId, required bool isVideo}) {
    if (_disposed) return;
    if (_activeCallId == callId && _ringToneTimer != null) return;

    _activeCallId = callId;
    _ringToneTimer?.cancel();
    _playAlert();
    _ringToneTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _playAlert();
    });
  }

  void _playAlert() {
    try {
      SystemSound.play(SystemSoundType.alert);
    } catch (_) {}
    try {
      HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  @override
  void stopIncomingCall() {
    _ringToneTimer?.cancel();
    _ringToneTimer = null;
    _activeCallId = null;
  }

  @override
  void dispose() {
    _disposed = true;
    stopIncomingCall();
  }
}

final callProvider = NotifierProvider<CallNotifier, CallState>(
  CallNotifier.new,
);

class CallNotifier extends Notifier<CallState> {
  CallNotifier()
    : this._(
        null,
        RTCVideoRenderer(),
        RTCVideoRenderer(),
        const CallState(),
        SystemCallAlertController(),
      );

  CallNotifier.forTesting({
    required CallService callService,
    required RTCVideoRenderer localRenderer,
    required RTCVideoRenderer remoteRenderer,
    required CallState initialState,
    CallAlertController? alertController,
  }) : this._(
         callService,
         localRenderer,
         remoteRenderer,
         initialState,
         alertController ?? SystemCallAlertController(),
       );

  CallNotifier._(
    this._callService,
    this.localRenderer,
    this.remoteRenderer,
    this._initialState,
    this._alertController,
  );

  CallService? _callService;
  WsService? _ws;
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  Timer? _durationTimer;
  Timer? _signalingGraceTimer;
  DateTime? _connectedAt;

  final RTCVideoRenderer localRenderer;
  final RTCVideoRenderer remoteRenderer;
  final CallState _initialState;
  final CallAlertController _alertController;
  bool _renderersInitialized = false;
  Future<void> _serviceInitialization = Future<void>.value();

  Map<String, dynamic>? _pendingIncomingSdp;
  bool _acceptRequested = false;
  bool _localMediaReady = false;
  bool _answerInProgress = false;
  bool _mediaConnected = false;
  bool _hasConnectedSignaling = false;

  static const _resumeGrace = Duration(seconds: 30);

  @visibleForTesting
  void handleSignalingDisconnectForTesting() =>
      _handleSignalingDisconnect(null);

  @visibleForTesting
  void handleSignalingConnectedForTesting() => _handleSignalingConnected();

  @visibleForTesting
  void handleSignalingExhaustedForTesting() =>
      _handleSignalingReconnectExhausted();

  @visibleForTesting
  void handleWsEventForTesting(Map<String, dynamic> event) =>
      _handleWsEvent(event);

  @override
  CallState build() {
    if (_callService == null) {
      _initRenderers();
      _serviceInitialization = _connectWs();
    } else {
      _serviceInitialization = Future<void>.value();
      _configureCallService();
    }

    ref.onDispose(() {
      _durationTimer?.cancel();
      _signalingGraceTimer?.cancel();
      _wsSub?.cancel();
      _alertController.stopIncomingCall();
      _alertController.dispose();
      unawaited(_callService?.dispose() ?? Future<void>.value());
      _ws?.dispose();
      localRenderer.dispose();
      remoteRenderer.dispose();
    });

    return _initialState;
  }

  Future<void> _initRenderers() async {
    if (!_renderersInitialized) {
      await localRenderer.initialize();
      await remoteRenderer.initialize();
      _renderersInitialized = true;
    }
  }

  Future<String?> _getValidWsToken() async {
    if (!ref.mounted) return null;
    return ref.read(authRepositoryProvider).getValidAccessToken();
  }

  Future<void> _connectWs() async {
    try {
      final token = await TokenStorage().getAccessToken();
      if (token == null) return;
      final baseUrl = ApiClient.instance.options.baseUrl;
      final iceResponse = await ApiClient.instance.get<Map<String, dynamic>>(
        '/api/v1/calls/ice-servers',
      );
      final rawIceServers = iceResponse.data?['ice_servers'];
      if (rawIceServers is! List || rawIceServers.isEmpty) {
        throw StateError('The backend returned no ICE servers.');
      }
      final iceServers = rawIceServers
          .whereType<Map>()
          .map((server) => Map<String, dynamic>.from(server))
          .toList();
      if (iceServers.isEmpty) {
        throw StateError('The backend returned invalid ICE server entries.');
      }

      _ws = WsService(
        baseUrl,
        token,
        tokenProvider: _getValidWsToken,
        reconnectBaseDelay: const Duration(milliseconds: 500),
        reconnectMaxDelay: const Duration(seconds: 5),
        maxReconnectAttempts: 5,
        onConnected: _handleSignalingConnected,
        onDisconnected: _handleSignalingDisconnect,
        onAuthenticationFailed: _handleSignalingAuthenticationFailed,
        onReconnectExhausted: _handleSignalingReconnectExhausted,
      );
      _callService = CallService(_ws!, iceServers: iceServers);
      _configureCallService();

      _wsSub = _ws!.events.listen(_handleWsEvent, onError: (_) {});
      await _ws!.connect();
    } catch (error) {
      if (state.status != CallStatus.idle) {
        _setCallError('Call signaling setup failed: $error');
      }
    }
  }

  void _configureCallService() {
    final service = _callService!;
    service.onRemoteStream = (stream) {
      if (state.status == CallStatus.ended ||
          state.status == CallStatus.error ||
          state.isIdle) {
        unawaited(service.cleanupCall());
        return;
      }
      remoteRenderer.srcObject = stream;
    };

    service.onConnectionState = _handlePeerConnectionState;

    service.onIceCandidate = (candidate) {
      if (state.callId != null && state.conversationId != null) {
        service.sendIceCandidate(
          callId: state.callId!,
          conversationId: state.conversationId!,
          candidate: candidate,
        );
      }
    };
  }

  void _handlePeerConnectionState(RTCPeerConnectionState connectionState) {
    if (state.isIdle ||
        state.status == CallStatus.ended ||
        state.status == CallStatus.error) {
      return;
    }

    if (connectionState ==
        RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
      final service = _callService;
      final firstConnection = !_mediaConnected;
      _mediaConnected = true;
      _connectedAt ??= DateTime.now().subtract(
        Duration(seconds: state.durationSeconds),
      );
      state = state.copyWith(status: CallStatus.active);
      _startDurationTimer();
      _setPeerPresence(true);
      if (firstConnection &&
          service != null &&
          state.callId != null &&
          state.conversationId != null) {
        service.sendMediaConnected(
          callId: state.callId!,
          conversationId: state.conversationId!,
        );
      }
    } else if (connectionState ==
            RTCPeerConnectionState.RTCPeerConnectionStateDisconnected &&
        state.status == CallStatus.active) {
      state = state.copyWith(status: CallStatus.reconnecting);
    } else if (connectionState ==
        RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
      _setCallError(
        'Peer connection failed. Check the network and TURN configuration.',
      );
    }
  }

  void _handleWsEvent(Map<String, dynamic> event) {
    final type = event['type'] as String? ?? '';
    final payload = event['payload'] as Map<String, dynamic>? ?? {};

    switch (type) {
      case 'call.initiated':
        final callId = payload['call_id'] as String?;
        final convId = payload['conversation_id'] as String?;
        final callerId = payload['caller_id'] as String?;
        final callerName = payload['caller_name'] as String? ?? 'Incoming Call';
        final isVideo = payload['is_video'] as bool? ?? false;

        if (callId != null && convId != null && callerId != null) {
          if (state.callId == callId) return;
          if (!state.isIdle &&
              state.status != CallStatus.ended &&
              state.status != CallStatus.error) {
            _callService?.rejectCall(
              callId: callId,
              conversationId: convId,
              reason: 'busy',
            );
            return;
          }
          _pendingIncomingSdp = null;
          _acceptRequested = false;
          _localMediaReady = false;
          state = CallState(
            status: CallStatus.incoming,
            callId: callId,
            conversationId: convId,
            peerId: callerId,
            peerName: callerName,
            isVideo: isVideo,
            stateVersion: payload['state_version'] as int? ?? 0,
          );
          _alertController.startIncomingCall(callId: callId, isVideo: isVideo);
          _setPeerPresence(true);
        }
        break;

      case 'call.offer':
        final sdp = payload['sdp'] as Map<String, dynamic>?;
        if (sdp != null && _matchesCall(payload)) {
          _pendingIncomingSdp = sdp;
          if (_acceptRequested && _localMediaReady) {
            unawaited(_completeIncomingAcceptance());
          }
        }
        break;

      case 'call.accepted':
        if (_matchesCall(payload) &&
            state.isCalling &&
            _applyServerStateVersion(payload)) {
          state = state.copyWith(status: CallStatus.connecting);
        }
        break;

      case 'call.suspended':
        if (_matchesCall(payload) &&
            _mediaConnected &&
            _applyServerStateVersion(payload)) {
          state = state.copyWith(status: CallStatus.reconnecting);
          _startSignalingGraceTimer(payload['grace_deadline'] as String?);
        }
        break;

      case 'call.resumed':
        if (_matchesCall(payload) && _applyServerStateVersion(payload)) {
          _signalingGraceTimer?.cancel();
          _signalingGraceTimer = null;
          _callService?.confirmResume();
          _mediaConnected = true;
          state = state.copyWith(status: CallStatus.active, clearError: true);
          _startDurationTimer();
          _setPeerPresence(true);
        }
        break;

      case 'call.answer':
        final sdp = payload['sdp'] as Map<String, dynamic>?;
        if (sdp != null && _matchesCall(payload)) {
          unawaited(_handleRemoteAnswer(sdp));
        }
        break;

      case 'call.ice_candidate':
        if (_callService != null && _matchesCall(payload)) {
          unawaited(_addRemoteIceCandidate(payload));
        }
        break;

      case 'call.rejected':
        if (_matchesCall(payload) && _applyServerStateVersion(payload)) {
          _finishCall(
            status: CallStatus.ended,
            message: payload['reason'] as String? ?? 'Call declined',
          );
        }
        break;

      case 'call.ended':
        if (_matchesCall(payload) && _applyServerStateVersion(payload)) {
          _finishCall(
            status: CallStatus.ended,
            message: payload['reason'] as String?,
          );
        }
        break;

      case 'call.busy':
      case 'call.unavailable':
        if (_matchesCall(payload) && _applyServerStateVersion(payload)) {
          _finishCall(
            status: CallStatus.error,
            message: _availabilityMessage(payload['reason'] as String?),
          );
        }
        break;

      case 'call.error':
        if (state.callId != null &&
            _matchesCall(payload) &&
            _applyServerStateVersion(payload)) {
          _finishCall(
            status: CallStatus.error,
            message:
                (payload['detail'] ??
                        payload['message'] ??
                        payload['error'] ??
                        'Call signaling error')
                    as String,
          );
        }
        break;
    }
  }

  bool _matchesCall(Map<String, dynamic> payload) =>
      payload['call_id'] == state.callId &&
      payload['conversation_id'] == state.conversationId;

  bool _applyServerStateVersion(Map<String, dynamic> payload) {
    final version = payload['state_version'];
    if (version is! int) return true;
    if (version < state.stateVersion) return false;
    if (version > state.stateVersion) {
      state = state.copyWith(stateVersion: version);
    }
    return true;
  }

  String _availabilityMessage(String? reason) => switch (reason) {
    'offline' => 'User is offline',
    'no_answer' => 'No answer. The call timed out.',
    'setup_timeout' => 'Call setup timed out.',
    _ => 'User is busy or unavailable.',
  };

  /// Reflect the engaged peer's caller-visible call state in the presence map.
  ///
  /// Marking is unconditional while a call is engaged. On teardown we only
  /// restore ``online`` when we had flagged the peer ``in_call`` — otherwise we
  /// leave the seeded server state untouched (e.g. a peer that was offline).
  void _setPeerPresence(bool inCall) {
    final peerId = state.peerId;
    if (peerId == null) return;
    final notifier = ref.read(presenceProvider.notifier);
    if (inCall) {
      notifier.set(peerId, PresenceStatus.inCall);
      return;
    }
    if (ref.read(presenceProvider).statusFor(peerId) == PresenceStatus.inCall) {
      notifier.set(peerId, PresenceStatus.online);
    }
  }

  Future<void> _handleRemoteAnswer(Map<String, dynamic> sdp) async {
    try {
      await _callService?.handleRemoteAnswer(sdp);
    } catch (error) {
      _setCallError('Could not apply the remote answer: $error');
    }
  }

  Future<void> _addRemoteIceCandidate(Map<String, dynamic> payload) async {
    try {
      await _callService?.addRemoteIceCandidate(payload);
    } catch (error) {
      _setCallError('Could not add a remote ICE candidate: $error');
    }
  }

  void _handleSignalingConnected() {
    if (!_hasConnectedSignaling) {
      _hasConnectedSignaling = true;
      return;
    }
    if (!_mediaConnected ||
        state.status != CallStatus.reconnecting ||
        state.callId == null ||
        state.conversationId == null) {
      return;
    }
    final service = _callService;
    if (service == null) {
      _setCallError('Call resume credentials are unavailable.');
      return;
    }
    service.sendResume(
      callId: state.callId!,
      conversationId: state.conversationId!,
    );
  }

  void _handleSignalingDisconnect(Object? error) {
    if (state.isIdle ||
        state.status == CallStatus.ended ||
        state.status == CallStatus.error) {
      return;
    }
    if (_mediaConnected && state.callId != null) {
      state = state.copyWith(status: CallStatus.reconnecting, clearError: true);
      _startSignalingGraceTimer();
      return;
    }
    _setCallError('Signaling was lost before the call became resumable.');
  }

  void _handleSignalingAuthenticationFailed() {
    if (!state.isIdle &&
        state.status != CallStatus.ended &&
        state.status != CallStatus.error) {
      _setCallError('Call session expired; the call cannot be resumed.');
    }
  }

  void _handleSignalingReconnectExhausted() {
    if (state.status == CallStatus.reconnecting) {
      _setCallError('Could not reconnect call signaling in time.');
    }
  }

  void _startSignalingGraceTimer([String? deadline]) {
    _signalingGraceTimer?.cancel();
    var remaining = _resumeGrace;
    if (deadline != null) {
      final parsedDeadline = DateTime.tryParse(deadline)?.toLocal();
      if (parsedDeadline != null) {
        remaining = parsedDeadline.difference(DateTime.now());
      }
    }
    if (remaining <= Duration.zero) {
      _setCallError('Call signaling resume window expired.');
      return;
    }
    _signalingGraceTimer = Timer(remaining, () {
      if (state.status == CallStatus.reconnecting) {
        _setCallError('Call signaling resume window expired.');
      }
    });
  }

  void _setCallError(String message) {
    _finishCall(status: CallStatus.error, message: message);
  }

  void _finishCall({required CallStatus status, String? message}) {
    _alertController.stopIncomingCall();
    if (state.status == CallStatus.ended || state.status == CallStatus.error) {
      return;
    }
    _stopDurationTimer();
    _signalingGraceTimer?.cancel();
    _signalingGraceTimer = null;
    _setPeerPresence(false);
    _pendingIncomingSdp = null;
    _acceptRequested = false;
    _localMediaReady = false;
    _answerInProgress = false;
    _connectedAt = null;
    _mediaConnected = false;
    unawaited(_cleanupMedia());
    state = state.copyWith(status: status, errorMessage: message);
  }

  // ── Call Actions ─────────────────────────────────────────────────────────────

  Future<void> initiateCall({
    required String conversationId,
    required String targetUserId,
    required String targetUserName,
    required bool isVideo,
  }) async {
    if (!state.isIdle &&
        state.status != CallStatus.ended &&
        state.status != CallStatus.error) {
      return;
    }
    state = CallState(
      status: CallStatus.calling,
      conversationId: conversationId,
      peerId: targetUserId,
      peerName: targetUserName,
      isVideo: isVideo,
    );
    await _serviceInitialization;
    if (_callService == null) {
      _setCallError('Call service is not connected.');
      return;
    }
    if (!_callService!.isSignalingConnected) {
      _setCallError('Call signaling is not connected.');
      return;
    }

    try {
      await _initRenderers();
      final granted = await _callService!.requestPermissions(isVideo: isVideo);
      if (!granted) {
        _setCallError('Microphone and Camera permissions are required.');
        return;
      }
      final localStream = await _callService!.openLocalMedia(isVideo: isVideo);
      localRenderer.srcObject = localStream;
      final callId = await _callService!.initiateCall(
        conversationId: conversationId,
        targetUserId: targetUserId,
        isVideo: isVideo,
        onCallId: (id) => state = state.copyWith(callId: id),
      );

      if (callId == null) {
        final failedCallId = state.callId;
        if (failedCallId != null) {
          _callService!.endCall(
            callId: failedCallId,
            conversationId: conversationId,
            reason: 'setup_failed',
          );
        }
        _setCallError('Failed to initiate call signaling.');
      }
    } catch (e) {
      _setCallError('Failed to start the call: $e');
    }
  }

  Future<void> acceptCall() async {
    if (_acceptRequested ||
        _callService == null ||
        state.callId == null ||
        state.conversationId == null) {
      return;
    }

    _acceptRequested = true;
    if (state.status == CallStatus.incoming) {
      _alertController.stopIncomingCall();
    }
    state = state.copyWith(status: CallStatus.connecting, clearError: true);
    try {
      await _serviceInitialization;
      final service = _callService;
      if (service == null) throw StateError('Call service is not connected.');
      await _initRenderers();
      final granted = await service.requestPermissions(isVideo: state.isVideo);
      if (!granted) {
        service.rejectCall(
          callId: state.callId!,
          conversationId: state.conversationId!,
          reason: 'permission_denied',
        );
        _setCallError('Microphone and Camera permissions are required.');
        return;
      }
      final localStream = await _callService!.openLocalMedia(
        isVideo: state.isVideo,
      );
      localRenderer.srcObject = localStream;
      _localMediaReady = true;
      _callService!.sendAccept(
        callId: state.callId!,
        conversationId: state.conversationId!,
      );
      await _completeIncomingAcceptance();
    } catch (e) {
      _setCallError('Failed to accept call: $e');
    }
  }

  Future<void> _completeIncomingAcceptance() async {
    if (!_acceptRequested ||
        !_localMediaReady ||
        _answerInProgress ||
        _pendingIncomingSdp == null ||
        _callService == null ||
        state.callId == null ||
        state.conversationId == null) {
      return;
    }
    _answerInProgress = true;
    try {
      await _callService!.acceptIncomingOffer(
        callId: state.callId!,
        conversationId: state.conversationId!,
        sdp: _pendingIncomingSdp!,
      );
      _pendingIncomingSdp = null;
    } catch (error) {
      _setCallError('Could not negotiate the incoming call: $error');
    } finally {
      _answerInProgress = false;
    }
  }

  void rejectCall({String reason = 'rejected'}) {
    if (state.status == CallStatus.ended || state.status == CallStatus.error) {
      return;
    }
    if (state.status == CallStatus.incoming) {
      _alertController.stopIncomingCall();
    }
    if (state.callId != null && state.conversationId != null) {
      _callService?.rejectCall(
        callId: state.callId!,
        conversationId: state.conversationId!,
        reason: reason,
      );
    }
    _stopDurationTimer();
    _signalingGraceTimer?.cancel();
    _signalingGraceTimer = null;
    _connectedAt = null;
    _mediaConnected = false;
    _cleanupMedia();
    _setPeerPresence(false);
    state = state.copyWith(status: CallStatus.ended);
  }

  void endCall({String reason = 'hung_up'}) {
    if (state.status == CallStatus.ended || state.status == CallStatus.error) {
      return;
    }
    if (state.status == CallStatus.incoming) {
      _alertController.stopIncomingCall();
    }
    if (state.callId != null && state.conversationId != null) {
      _callService?.endCall(
        callId: state.callId!,
        conversationId: state.conversationId!,
        reason: reason,
      );
    }
    _stopDurationTimer();
    _signalingGraceTimer?.cancel();
    _signalingGraceTimer = null;
    _connectedAt = null;
    _mediaConnected = false;
    _cleanupMedia();
    _setPeerPresence(false);
    state = state.copyWith(status: CallStatus.ended);
  }

  void toggleMute() {
    if (_callService == null) return;
    final isMuted = _callService!.toggleMute();
    state = state.copyWith(isMuted: isMuted);
  }

  void toggleCamera() {
    if (_callService == null) return;
    final isCameraOff = _callService!.toggleCamera();
    state = state.copyWith(isCameraOff: isCameraOff);
  }

  Future<void> switchCamera() async {
    if (_callService == null) return;
    await _callService!.switchCamera();
  }

  void resetCallState() {
    _alertController.stopIncomingCall();
    _stopDurationTimer();
    _signalingGraceTimer?.cancel();
    _signalingGraceTimer = null;
    _connectedAt = null;
    _mediaConnected = false;
    _cleanupMedia();
    _pendingIncomingSdp = null;
    _setPeerPresence(false);
    state = const CallState();
  }

  void _startDurationTimer() {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final connectedAt = _connectedAt;
      if (connectedAt == null) return;
      state = state.copyWith(
        durationSeconds: DateTime.now().difference(connectedAt).inSeconds,
      );
    });
  }

  void _stopDurationTimer() {
    _durationTimer?.cancel();
    _durationTimer = null;
  }

  Future<void> _cleanupMedia() async {
    localRenderer.srcObject = null;
    remoteRenderer.srcObject = null;
    await _callService?.cleanupCall();
  }
}
