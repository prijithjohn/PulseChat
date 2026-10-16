import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/models/call_state.dart';
import '../providers/call_provider.dart';

class CallScreen extends ConsumerWidget {
  final String conversationId;

  const CallScreen({super.key, required this.conversationId});

  String _formatDuration(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final callState = ref.watch(callProvider);
    final notifier = ref.read(callProvider.notifier);

    ref.listen<CallState>(callProvider, (prev, next) {
      if (next.status == CallStatus.ended || next.status == CallStatus.idle) {
        Future.delayed(const Duration(milliseconds: 600), () {
          if (context.mounted) {
            notifier.resetCallState();
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/conversations/$conversationId');
            }
          }
        });
      }
    });

    final isVideo = callState.isVideo;
    final isCalling = callState.status == CallStatus.calling;
    final isConnecting = callState.status == CallStatus.connecting;
    final isActive = callState.status == CallStatus.active;
    final isEnded = callState.status == CallStatus.ended;
    final isError = callState.status == CallStatus.error;

    String subtitleText;
    if (isCalling) {
      subtitleText = 'Calling...';
    } else if (callState.status == CallStatus.reconnecting) {
      subtitleText = 'Reconnecting...';
    } else if (isConnecting) {
      subtitleText = 'Connecting...';
    } else if (isActive) {
      subtitleText = _formatDuration(callState.durationSeconds);
    } else if (isEnded) {
      subtitleText = 'Call ended';
    } else if (isError) {
      subtitleText = callState.errorMessage ?? 'Call failed';
    } else {
      subtitleText = '';
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: Stack(
        children: [
          // ── Remote Video View (or Avatar background) ─────────────────────
          if (isVideo && isActive)
            Positioned.fill(
              child: RTCVideoView(
                notifier.remoteRenderer,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              ),
            )
          else
            Positioned.fill(
              child: Container(
                color: const Color(0xFF0F172A),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: isVideo
                                ? [
                                    const Color(0xFF8B5CF6),
                                    const Color(0xFF6366F1),
                                  ]
                                : [
                                    const Color(0xFF3B82F6),
                                    const Color(0xFF06B6D4),
                                  ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color:
                                  (isVideo
                                          ? const Color(0xFF8B5CF6)
                                          : const Color(0xFF3B82F6))
                                      .withValues(alpha: 0.3),
                              blurRadius: 30,
                              spreadRadius: 6,
                            ),
                          ],
                        ),
                        child: Center(
                          child: Text(
                            (callState.peerName != null &&
                                    callState.peerName!.isNotEmpty)
                                ? callState.peerName![0].toUpperCase()
                                : '?',
                            style: const TextStyle(
                              fontSize: 48,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        callState.peerName ?? 'PulseChat Call',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        subtitleText,
                        style: TextStyle(
                          fontSize: 16,
                          color: isError ? AppTheme.error : Colors.white70,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (isActive && callState.showDurationWarning) ...[
                        const SizedBox(height: 16),
                        Container(
                          constraints: const BoxConstraints(maxWidth: 360),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF854D0E),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'This call has reached 45 minutes. It will stay connected until someone ends it.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

          // ── Local Video Floating Overlay (PiP) ───────────────────────────
          if (isVideo && !callState.isCameraOff)
            Positioned(
              right: 16,
              top: 60,
              width: 100,
              height: 140,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    border: Border.all(color: Colors.white24, width: 1.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: RTCVideoView(
                    notifier.localRenderer,
                    mirror: true,
                    objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  ),
                ),
              ),
            ),

          // ── Top Bar with Peer Info & Back Button ─────────────────────────
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.black87, Colors.transparent],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
                      onPressed: () {
                        if (context.canPop()) {
                          context.pop();
                        } else {
                          context.go('/conversations/$conversationId');
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    if (isVideo && isActive)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            callState.peerName ?? 'Call',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            subtitleText,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),

          // ── Bottom Action Controls ───────────────────────────────────────
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  vertical: 24,
                  horizontal: 20,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.85),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    // Mute / Unmute
                    _CallActionButton(
                      icon: callState.isMuted
                          ? Icons.mic_off_rounded
                          : Icons.mic_rounded,
                      isActive: callState.isMuted,
                      onTap: notifier.toggleMute,
                    ),

                    // Camera On / Off (video call only)
                    if (isVideo)
                      _CallActionButton(
                        icon: callState.isCameraOff
                            ? Icons.videocam_off_rounded
                            : Icons.videocam_rounded,
                        isActive: callState.isCameraOff,
                        onTap: notifier.toggleCamera,
                      ),

                    // Switch Camera (video call only)
                    if (isVideo)
                      _CallActionButton(
                        icon: Icons.cameraswitch_rounded,
                        isActive: false,
                        onTap: notifier.switchCamera,
                      ),

                    // End Call
                    Material(
                      color: const Color(0xFFEF4444),
                      shape: const CircleBorder(),
                      elevation: 4,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          notifier.endCall();
                        },
                        child: const Padding(
                          padding: EdgeInsets.all(18),
                          child: Icon(
                            Icons.call_end_rounded,
                            size: 28,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CallActionButton extends StatelessWidget {
  final IconData icon;
  final bool isActive;
  final VoidCallback onTap;

  const _CallActionButton({
    required this.icon,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isActive ? Colors.white : Colors.white24,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Icon(
            icon,
            size: 24,
            color: isActive ? const Color(0xFF0F172A) : Colors.white,
          ),
        ),
      ),
    );
  }
}
