import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/storage/token_storage.dart';
import '../../../conversation/data/ws_service.dart';
import '../../data/call_service.dart';
import '../../domain/models/call_state.dart';

final callProvider = NotifierProvider<CallNotifier, CallState>(CallNotifier.new);

class CallNotifier extends Notifier<CallState> {
  CallService? _callService;
  WsService? _ws;
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  Timer? _durationTimer;

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _renderersInitialized = false;

  Map<String, dynamic>? _pendingIncomingSdp;

  @override
  CallState build() {
    _initRenderers();
    _connectWs();

    ref.onDispose(() {
      _durationTimer?.cancel();
      _wsSub?.cancel();
      _ws?.dispose();
      _callService?.dispose();
      localRenderer.dispose();
      remoteRenderer.dispose();
    });

    return const CallState();
  }

  Future<void> _initRenderers() async {
    if (!_renderersInitialized) {
      await localRenderer.initialize();
      await remoteRenderer.initialize();
      _renderersInitialized = true;
    }
  }

  Future<void> _connectWs() async {
    try {
      final token = await TokenStorage().getAccessToken();
      if (token == null) return;
      final baseUrl = ApiClient.instance.options.baseUrl;
      _ws = WsService(baseUrl, token);
      _callService = CallService(_ws!);

      _callService!.onRemoteStream = (stream) {
        remoteRenderer.srcObject = stream;
        state = state.copyWith(status: CallStatus.active);
        _startDurationTimer();
      };

      _callService!.onIceCandidate = (candidate) {
        if (state.callId != null && state.conversationId != null) {
          _callService!.sendIceCandidate(
            callId: state.callId!,
            conversationId: state.conversationId!,
            candidate: candidate,
          );
        }
      };

      _wsSub = _ws!.events.listen(_handleWsEvent);
      await _ws!.connect();
    } catch (_) {}
  }

  void _handleWsEvent(Map<String, dynamic> event) {
    final type = event['type'] as String? ?? '';
    final payload = event['payload'] as Map<String, dynamic>? ?? {};

    switch (type) {
      case 'call.invite':
        final callId = payload['call_id'] as String?;
        final convId = payload['conversation_id'] as String?;
        final callerId = payload['caller_id'] as String?;
        final callerName = payload['caller_name'] as String? ?? 'Incoming Call';
        final isVideo = payload['is_video'] as bool? ?? false;

        if (callId != null && convId != null && callerId != null) {
          state = CallState(
            status: CallStatus.incoming,
            callId: callId,
            conversationId: convId,
            peerId: callerId,
            peerName: callerName,
            isVideo: isVideo,
          );
        }
        break;

      case 'call.offer':
        final sdp = payload['sdp'] as Map<String, dynamic>?;
        if (sdp != null) {
          _pendingIncomingSdp = sdp;
        }
        break;

      case 'call.answer':
        final sdp = payload['sdp'] as Map<String, dynamic>?;
        if (sdp != null && _callService != null) {
          _callService!.handleRemoteAnswer(sdp);
          state = state.copyWith(status: CallStatus.active);
          _startDurationTimer();
        }
        break;

      case 'call.ice_candidate':
        if (_callService != null) {
          _callService!.addRemoteIceCandidate(payload);
        }
        break;

      case 'call.reject':
      case 'call.rejected':
        _stopDurationTimer();
        _cleanupMedia();
        state = state.copyWith(
          status: CallStatus.ended,
          errorMessage: payload['reason'] as String? ?? 'Call declined',
        );
        break;

      case 'call.end':
      case 'call.ended':
        _stopDurationTimer();
        _cleanupMedia();
        state = state.copyWith(status: CallStatus.ended);
        break;

      case 'call.busy':
        _stopDurationTimer();
        _cleanupMedia();
        state = state.copyWith(
          status: CallStatus.error,
          errorMessage: 'User is busy on another call.',
        );
        break;

      case 'call.error':
        _stopDurationTimer();
        _cleanupMedia();
        state = state.copyWith(
          status: CallStatus.error,
          errorMessage: (payload['detail'] ?? payload['message'] ?? 'Call signaling error') as String,
        );
        break;
    }
  }

  // ── Call Actions ─────────────────────────────────────────────────────────────

  Future<void> initiateCall({
    required String conversationId,
    required String targetUserId,
    required String targetUserName,
    required bool isVideo,
  }) async {
    if (_callService == null) {
      state = state.copyWith(
        status: CallStatus.error,
        errorMessage: 'Call service is not connected.',
      );
      return;
    }

    await _initRenderers();

    final granted = await _callService!.requestPermissions(isVideo: isVideo);
    if (!granted) {
      state = state.copyWith(
        status: CallStatus.error,
        errorMessage: 'Microphone and Camera permissions are required.',
      );
      return;
    }

    try {
      final localStream = await _callService!.openLocalMedia(isVideo: isVideo);
      localRenderer.srcObject = localStream;

      state = CallState(
        status: CallStatus.calling,
        conversationId: conversationId,
        peerId: targetUserId,
        peerName: targetUserName,
        isVideo: isVideo,
      );

      final callId = await _callService!.initiateCall(
        conversationId: conversationId,
        targetUserId: targetUserId,
        isVideo: isVideo,
      );

      if (callId == null) {
        _cleanupMedia();
        state = state.copyWith(
          status: CallStatus.error,
          errorMessage: 'Failed to initiate call.',
        );
      } else {
        state = state.copyWith(callId: callId);
      }
    } catch (e) {
      _cleanupMedia();
      state = state.copyWith(
        status: CallStatus.error,
        errorMessage: 'Failed to open local media: $e',
      );
    }
  }

  Future<void> acceptCall() async {
    if (_callService == null || state.callId == null || state.conversationId == null) {
      return;
    }

    await _initRenderers();

    final granted = await _callService!.requestPermissions(isVideo: state.isVideo);
    if (!granted) {
      rejectCall(reason: 'permission_denied');
      state = state.copyWith(
        status: CallStatus.error,
        errorMessage: 'Microphone and Camera permissions are required.',
      );
      return;
    }

    try {
      final localStream = await _callService!.openLocalMedia(isVideo: state.isVideo);
      localRenderer.srcObject = localStream;

      state = state.copyWith(status: CallStatus.connecting);

      final sdp = _pendingIncomingSdp ?? {};
      await _callService!.acceptIncomingOffer(
        callId: state.callId!,
        conversationId: state.conversationId!,
        sdp: sdp,
      );

      state = state.copyWith(status: CallStatus.active);
      _startDurationTimer();
    } catch (e) {
      _cleanupMedia();
      state = state.copyWith(
        status: CallStatus.error,
        errorMessage: 'Failed to accept call: $e',
      );
    }
  }

  void rejectCall({String reason = 'rejected'}) {
    if (state.callId != null && state.conversationId != null) {
      _callService?.rejectCall(
        callId: state.callId!,
        conversationId: state.conversationId!,
        reason: reason,
      );
    }
    _stopDurationTimer();
    _cleanupMedia();
    state = state.copyWith(status: CallStatus.ended);
  }

  void endCall({String reason = 'hung_up'}) {
    if (state.callId != null && state.conversationId != null) {
      _callService?.endCall(
        callId: state.callId!,
        conversationId: state.conversationId!,
        reason: reason,
      );
    }
    _stopDurationTimer();
    _cleanupMedia();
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
    _stopDurationTimer();
    _cleanupMedia();
    _pendingIncomingSdp = null;
    state = const CallState();
  }

  void _startDurationTimer() {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      state = state.copyWith(durationSeconds: state.durationSeconds + 1);
    });
  }

  void _stopDurationTimer() {
    _durationTimer?.cancel();
    _durationTimer = null;
  }

  void _cleanupMedia() {
    localRenderer.srcObject = null;
    remoteRenderer.srcObject = null;
  }
}
