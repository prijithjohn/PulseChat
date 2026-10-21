import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Live presence of a 1-to-1 peer.
///
/// Derived from the backend connection manager (online/offline) plus the
/// in-call state reported by the call flow.
enum PresenceStatus { offline, online, inCall }

/// Colour used for a presence dot.
Color presenceColor(PresenceStatus status) {
  switch (status) {
    case PresenceStatus.online:
      return const Color(0xFF22C55E); // green
    case PresenceStatus.inCall:
      return const Color(0xFFEF4444); // red
    case PresenceStatus.offline:
      return const Color(0xFF9CA3AF); // gray
  }
}

class PresenceState {
  final Map<String, PresenceStatus> byUser;

  const PresenceState({this.byUser = const {}});

  PresenceStatus statusFor(String? userId) {
    if (userId == null || userId.isEmpty) return PresenceStatus.offline;
    return byUser[userId] ?? PresenceStatus.offline;
  }

  PresenceState copyWith({Map<String, PresenceStatus>? byUser}) {
    return PresenceState(byUser: byUser ?? this.byUser);
  }
}

/// App-wide, user-id-keyed presence store.
///
/// Fed by conversation summaries (initial snapshot) and realtime presence
/// events, and adjusted locally by the call flow while a call is engaged.
class PresenceNotifier extends Notifier<PresenceState> {
  @override
  PresenceState build() => const PresenceState();

  void set(String userId, PresenceStatus status) {
    if (userId.isEmpty || state.byUser[userId] == status) return;
    state = state.copyWith(byUser: {...state.byUser, userId: status});
  }

  void seed(Map<String, PresenceStatus> values) {
    if (values.isEmpty) return;
    final next = {...state.byUser};
    var changed = false;
    values.forEach((userId, status) {
      if (userId.isEmpty) return;
      if (next[userId] != status) {
        next[userId] = status;
        changed = true;
      }
    });
    if (changed) state = state.copyWith(byUser: next);
  }
}

final presenceProvider = NotifierProvider<PresenceNotifier, PresenceState>(
  PresenceNotifier.new,
);
