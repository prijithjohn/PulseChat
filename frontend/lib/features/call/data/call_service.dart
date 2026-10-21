import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

import '../../conversation/data/ws_service.dart';

/// Encapsulates all WebRTC peer-connection and media-stream management.
///
/// Signaling messages are sent over the existing [WsService] channel.
/// Callers register [onRemoteStream], [onIceCandidate], and [onSignalingEvent]
/// callbacks before calling [initiateCall] or [acceptIncomingOffer].
class CallService {
  CallService(this._ws, {required this._iceServers});

  final WsService _ws;
  final List<Map<String, dynamic>> _iceServers;
  static const _uuid = Uuid();

  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  final List<RTCIceCandidate> _pendingRemoteCandidates = [];
  bool _remoteDescriptionReady = false;
  String? _resumeSecret;
  String? _pendingResumeRequestId;

  /// Fires when the remote video/audio track is ready.
  void Function(MediaStream)? onRemoteStream;

  /// Fires when a new local ICE candidate is gathered.
  void Function(RTCIceCandidate)? onIceCandidate;

  /// Fires when the peer connection changes state.
  void Function(RTCPeerConnectionState)? onConnectionState;

  // ─── Permissions ────────────────────────────────────────────────────────────

  /// Request microphone (+ camera for video) permissions.
  ///
  /// Returns `true` if all required permissions are granted.
  Future<bool> requestPermissions({required bool isVideo}) async {
    final perms = [Permission.microphone];
    if (isVideo) perms.add(Permission.camera);
    final results = await perms.request();
    return results.values.every((s) => s.isGranted);
  }

  // ─── Media ──────────────────────────────────────────────────────────────────

  /// Open local microphone (and optionally camera).
  Future<MediaStream> openLocalMedia({required bool isVideo}) async {
    _localStream = await navigator.mediaDevices.getUserMedia({
      // Lightweight DSP keeps voice intelligible on both ends of the call.
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
        'googEchoCancellation': true,
        'googNoiseSuppression': true,
        'googAutoGainControl': true,
      },
      'video': isVideo
          ? {
              'facingMode': 'user',
              'width': {'ideal': 1280, 'max': 1280},
              'height': {'ideal': 720, 'max': 720},
              'frameRate': {'ideal': 30, 'max': 30},
            }
          : false,
    });
    return _localStream!;
  }

  MediaStream? get localStream => _localStream;
  MediaStream? get remoteStream => _remoteStream;
  bool get isSignalingConnected => _ws.isConnected;

  String _ensureResumeSecret() {
    return _resumeSecret ??= base64Url
        .encode(List<int>.generate(32, (_) => Random.secure().nextInt(256)))
        .replaceAll('=', '');
  }

  Map<String, dynamic> createResumePayload({
    required String callId,
    required String conversationId,
  }) {
    return {
      'call_id': callId,
      'conversation_id': conversationId,
      'resume_secret': _ensureResumeSecret(),
      'resume_request_id': _pendingResumeRequestId ??= _uuid.v4(),
    };
  }

  void sendResume({required String callId, required String conversationId}) {
    _ws.send(
      'call.resume',
      createResumePayload(callId: callId, conversationId: conversationId),
    );
  }

  void confirmResume() {
    _pendingResumeRequestId = null;
  }

  void sendMediaConnected({
    required String callId,
    required String conversationId,
  }) {
    _ws.send('call.media_connected', {
      'call_id': callId,
      'conversation_id': conversationId,
    });
  }

  // ─── Peer Connection ─────────────────────────────────────────────────────────

  Future<RTCPeerConnection> _createPeerConnection() async {
    final config = {
      'iceServers': _iceServers,
      'sdpSemantics': 'unified-plan',
      // Max-bundle + rtcp-mux consolidate media onto as few transports as
      // possible, which shortens ICE setup and stabilises the connection.
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
      'iceCandidatePoolSize': 4,
    };
    _remoteDescriptionReady = false;
    final pc = await createPeerConnection(config);

    pc.onIceCandidate = (candidate) {
      onIceCandidate?.call(candidate);
    };

    pc.onConnectionState = (state) {
      onConnectionState?.call(state);
    };

    pc.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams[0];
        onRemoteStream?.call(_remoteStream!);
      }
    };

    // Add local tracks
    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        await pc.addTrack(track, _localStream!);
      }
    }

    // Apply sensible send bitrates/framerate so quality stays stable on
    // constrained networks without saturating the uplink.
    await _tuneSenders(pc);

    _pc = pc;
    return pc;
  }

  Future<void> _tuneSenders(RTCPeerConnection pc) async {
    try {
      final senders = await pc.getSenders();
      for (final sender in senders) {
        final track = sender.track;
        if (track == null) continue;
        try {
          final params = sender.parameters;
          final encodings = params.encodings;
          if (encodings == null || encodings.isEmpty) continue;
          for (final encoding in encodings) {
            if (track.kind == 'video') {
              encoding.maxBitrate = 1500000;
              encoding.maxFramerate = 30;
            } else if (track.kind == 'audio') {
              encoding.maxBitrate = 64000;
            }
          }
          await sender.setParameters(params);
        } catch (_) {
          // Some platforms reject parameter tweaks; keep the default.
        }
      }
    } catch (_) {
      // getSenders is best-effort only.
    }
  }

  // ─── Outgoing Call ───────────────────────────────────────────────────────────

  /// Generate a fresh call-id and send `call.initiate` + SDP offer.
  ///
  /// Returns the generated `callId` on success, `null` on failure.
  Future<String?> initiateCall({
    required String conversationId,
    required String targetUserId,
    required bool isVideo,
    void Function(String callId)? onCallId,
  }) async {
    try {
      final callId = _uuid.v4();
      final resumeSecret = _ensureResumeSecret();
      _pendingRemoteCandidates.clear();
      onCallId?.call(callId);

      // Initiate phase (server routes invite to peer)
      _ws.send('call.initiate', {
        'call_id': callId,
        'conversation_id': conversationId,
        'target_user_id': targetUserId,
        'is_video': isVideo,
        'resume_secret': resumeSecret,
      });

      // Prepare media + connection
      final pc = await _createPeerConnection();
      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);

      // Send SDP offer
      _ws.send('call.offer', {
        'call_id': callId,
        'conversation_id': conversationId,
        'sdp': {'type': offer.type, 'sdp': offer.sdp},
        'is_video': isVideo,
      });

      return callId;
    } catch (e) {
      await cleanupCall();
      return null;
    }
  }

  // ─── Incoming Call ───────────────────────────────────────────────────────────

  /// Accept an incoming SDP offer.  Sends `call.answer` to the backend.
  Future<void> acceptIncomingOffer({
    required String callId,
    required String conversationId,
    required Map<String, dynamic> sdp,
  }) async {
    final pc = _pc ?? await _createPeerConnection();
    final remoteDesc = RTCSessionDescription(
      sdp['sdp'] as String,
      sdp['type'] as String,
    );
    await pc.setRemoteDescription(remoteDesc);
    _remoteDescriptionReady = true;
    await _drainRemoteCandidates();

    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);

    _ws.send('call.answer', {
      'call_id': callId,
      'conversation_id': conversationId,
      'sdp': {'type': answer.type, 'sdp': answer.sdp},
    });
  }

  void sendAccept({required String callId, required String conversationId}) {
    _ws.send('call.accept', {
      'call_id': callId,
      'conversation_id': conversationId,
      'resume_secret': _ensureResumeSecret(),
    });
  }

  /// Handle the remote SDP answer received from the peer.
  Future<void> handleRemoteAnswer(Map<String, dynamic> sdp) async {
    final pc = _pc;
    if (pc == null) throw StateError('Peer connection is not initialized.');
    final desc = RTCSessionDescription(
      sdp['sdp'] as String,
      sdp['type'] as String,
    );
    await pc.setRemoteDescription(desc);
    _remoteDescriptionReady = true;
    await _drainRemoteCandidates();
  }

  /// Add a remote ICE candidate to the peer connection.
  Future<void> addRemoteIceCandidate(Map<String, dynamic> data) async {
    final candidate = RTCIceCandidate(
      data['candidate'] as String,
      data['sdp_mid'] as String?,
      data['sdp_mline_index'] as int?,
    );
    final pc = _pc;
    if (pc == null || !_remoteDescriptionReady) {
      _pendingRemoteCandidates.add(candidate);
      return;
    }
    await pc.addCandidate(candidate);
  }

  Future<void> _drainRemoteCandidates() async {
    final pc = _pc;
    if (pc == null || !_remoteDescriptionReady) return;
    final candidates = List<RTCIceCandidate>.of(_pendingRemoteCandidates);
    _pendingRemoteCandidates.clear();
    for (final candidate in candidates) {
      await pc.addCandidate(candidate);
    }
  }

  // ─── Call Controls ───────────────────────────────────────────────────────────

  /// Toggle microphone mute.  Returns the new muted state.
  bool toggleMute() {
    final tracks = _localStream?.getAudioTracks() ?? [];
    if (tracks.isEmpty) return false;
    final newEnabled = !tracks.first.enabled;
    for (final t in tracks) {
      t.enabled = newEnabled;
    }
    return !newEnabled; // true == muted
  }

  /// Toggle camera on/off.  Returns the new camera-off state.
  bool toggleCamera() {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return false;
    final newEnabled = !tracks.first.enabled;
    for (final t in tracks) {
      t.enabled = newEnabled;
    }
    return !newEnabled; // true == camera off
  }

  /// Switch between front and rear cameras.
  Future<void> switchCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isNotEmpty) {
      await Helper.switchCamera(tracks.first);
    }
  }

  // ─── Signaling Helpers ───────────────────────────────────────────────────────

  /// Send a local ICE candidate to the backend for forwarding.
  void sendIceCandidate({
    required String callId,
    required String conversationId,
    required RTCIceCandidate candidate,
  }) {
    _ws.send('call.ice_candidate', {
      'call_id': callId,
      'conversation_id': conversationId,
      'candidate': candidate.candidate,
      'sdp_mid': candidate.sdpMid,
      'sdp_mline_index': candidate.sdpMLineIndex,
    });
  }

  /// Send a call rejection from the callee side.
  void rejectCall({
    required String callId,
    required String conversationId,
    String reason = 'rejected',
  }) {
    _ws.send('call.reject', {
      'call_id': callId,
      'conversation_id': conversationId,
      'reason': reason,
    });
    unawaited(cleanupCall());
  }

  /// Hang up an active or outgoing call.
  void endCall({
    required String callId,
    required String conversationId,
    String reason = 'hung_up',
  }) {
    _ws.send('call.end', {
      'call_id': callId,
      'conversation_id': conversationId,
      'reason': reason,
    });
    unawaited(cleanupCall());
  }

  // ─── Cleanup ─────────────────────────────────────────────────────────────────

  Future<void> cleanupCall() async {
    final peerConnection = _pc;
    final localStream = _localStream;
    final remoteStream = _remoteStream;
    _pc = null;
    _localStream = null;
    _remoteStream = null;
    _pendingRemoteCandidates.clear();
    _remoteDescriptionReady = false;
    _resumeSecret = null;
    _pendingResumeRequestId = null;

    localStream?.getTracks().forEach((track) => track.stop());
    if (localStream != null) await localStream.dispose();
    if (remoteStream != null && remoteStream != localStream) {
      await remoteStream.dispose();
    }
    await peerConnection?.close();
  }

  Future<void> dispose() => cleanupCall();
}
