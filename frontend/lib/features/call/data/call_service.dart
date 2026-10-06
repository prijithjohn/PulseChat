import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

import '../../conversation/data/ws_service.dart';

/// STUN server list used for ICE candidate gathering.
const _kIceServers = [
  {'urls': 'stun:stun.l.google.com:19302'},
  {'urls': 'stun:stun1.l.google.com:19302'},
];

/// Encapsulates all WebRTC peer-connection and media-stream management.
///
/// Signaling messages are sent over the existing [WsService] channel.
/// Callers register [onRemoteStream], [onIceCandidate], and [onSignalingEvent]
/// callbacks before calling [initiateCall] or [acceptIncomingOffer].
class CallService {
  CallService(this._ws);

  final WsService _ws;
  static const _uuid = Uuid();

  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _remoteStream;

  /// Fires when the remote video/audio track is ready.
  void Function(MediaStream)? onRemoteStream;

  /// Fires when a new local ICE candidate is gathered.
  void Function(RTCIceCandidate)? onIceCandidate;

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
      'audio': true,
      'video': isVideo
          ? {'facingMode': 'user', 'width': 640, 'height': 480}
          : false,
    });
    return _localStream!;
  }

  MediaStream? get localStream => _localStream;
  MediaStream? get remoteStream => _remoteStream;

  // ─── Peer Connection ─────────────────────────────────────────────────────────

  Future<RTCPeerConnection> _createPeerConnection() async {
    final config = {
      'iceServers': _kIceServers,
      'sdpSemantics': 'unified-plan',
    };
    final pc = await createPeerConnection(config);

    pc.onIceCandidate = (candidate) {
      onIceCandidate?.call(candidate);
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

    _pc = pc;
    return pc;
  }

  // ─── Outgoing Call ───────────────────────────────────────────────────────────

  /// Generate a fresh call-id and send `call.initiate` + SDP offer.
  ///
  /// Returns the generated `callId` on success, `null` on failure.
  Future<String?> initiateCall({
    required String conversationId,
    required String targetUserId,
    required bool isVideo,
  }) async {
    try {
      final callId = _uuid.v4();

      // Initiate phase (server routes invite to peer)
      _ws.send('call.initiate', {
        'call_id': callId,
        'conversation_id': conversationId,
        'target_user_id': targetUserId,
        'is_video': isVideo,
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
    try {
      final pc = await _createPeerConnection();

      final remoteDesc = RTCSessionDescription(
        sdp['sdp'] as String,
        sdp['type'] as String,
      );
      await pc.setRemoteDescription(remoteDesc);

      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);

      _ws.send('call.answer', {
        'call_id': callId,
        'conversation_id': conversationId,
        'sdp': {'type': answer.type, 'sdp': answer.sdp},
      });
    } catch (_) {}
  }

  /// Handle the remote SDP answer received from the peer.
  Future<void> handleRemoteAnswer(Map<String, dynamic> sdp) async {
    try {
      final desc = RTCSessionDescription(
        sdp['sdp'] as String,
        sdp['type'] as String,
      );
      await _pc?.setRemoteDescription(desc);
    } catch (_) {}
  }

  /// Add a remote ICE candidate to the peer connection.
  Future<void> addRemoteIceCandidate(Map<String, dynamic> data) async {
    try {
      final candidate = RTCIceCandidate(
        data['candidate'] as String,
        data['sdp_mid'] as String?,
        data['sdp_mline_index'] as int?,
      );
      await _pc?.addCandidate(candidate);
    } catch (_) {}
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
    _cleanup();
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
    _cleanup();
  }

  // ─── Cleanup ─────────────────────────────────────────────────────────────────

  void _cleanup() {
    _localStream?.getTracks().forEach((t) => t.stop());
    _localStream?.dispose();
    _localStream = null;

    _remoteStream?.dispose();
    _remoteStream = null;

    _pc?.close();
    _pc = null;
  }

  void dispose() => _cleanup();
}
