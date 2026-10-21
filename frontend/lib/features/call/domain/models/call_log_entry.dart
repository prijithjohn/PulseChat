/// A single persisted call record returned by `GET /api/v1/calls`.
///
/// Mirrors the backend `CallHistoryItem` schema. Times are parsed exactly as
/// the backend sends them (UTC instants); presentation code is responsible for
/// converting to a display timezone.
class CallLogEntry {
  final String id;
  final String conversationId;
  final String callerId;
  final String calleeId;
  final bool isVideo;
  final String status;
  final DateTime initiatedAt;
  final DateTime? acceptedAt;
  final DateTime? connectedAt;
  final DateTime? endedAt;
  final String? endReason;

  const CallLogEntry({
    required this.id,
    required this.conversationId,
    required this.callerId,
    required this.calleeId,
    required this.isVideo,
    required this.status,
    required this.initiatedAt,
    this.acceptedAt,
    this.connectedAt,
    this.endedAt,
    this.endReason,
  });

  factory CallLogEntry.fromJson(Map<String, dynamic> json) {
    return CallLogEntry(
      id: json['id'] as String,
      conversationId: json['conversation_id'] as String,
      callerId: json['caller_id'] as String,
      calleeId: json['callee_id'] as String,
      isVideo: json['is_video'] as bool? ?? false,
      status: json['status'] as String? ?? 'missed',
      initiatedAt: DateTime.parse(json['initiated_at'] as String),
      acceptedAt: json['accepted_at'] != null
          ? DateTime.tryParse(json['accepted_at'] as String)
          : null,
      connectedAt: json['connected_at'] != null
          ? DateTime.tryParse(json['connected_at'] as String)
          : null,
      endedAt: json['ended_at'] != null
          ? DateTime.tryParse(json['ended_at'] as String)
          : null,
      endReason: json['end_reason'] as String?,
    );
  }

  /// The other party's user id, given the current user's id.
  String otherParty(String me) => callerId == me ? calleeId : callerId;

  /// Whether this call was placed by the current user.
  bool isOutgoing(String me) => callerId == me;

  /// True when the current user was called and the call never connected —
  /// i.e. an unanswered / missed call (shown in red like WhatsApp).
  bool isMissedFor(String me) => calleeId == me && connectedAt == null;

  /// Talk time, from connect to end. Null when the call never connected.
  Duration? get duration {
    final start = connectedAt;
    final stop = endedAt;
    if (start == null || stop == null) return null;
    final d = stop.difference(start);
    return d.isNegative ? null : d;
  }
}
