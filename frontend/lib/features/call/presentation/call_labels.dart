/// Formatting helpers for call-history labels.
///
/// The call log renders its metadata as a single line, e.g.
/// `Outgoing · Video · 00:14`. Keeping the separator and the part order in one
/// place means the label is built consistently instead of being concatenated
/// ad hoc (and it makes the exact characters unit-testable).
library;

/// U+00B7 MIDDLE DOT — the separator between call metadata parts.
///
/// This is the proper single Unicode punctuation character, not the
/// two-code-point sequence U+00C2 U+00B7 that earlier builds rendered.
const String callMetadataSeparator = '·';

/// Formats a talk time as `mm:ss`.
///
/// Minutes are not capped at two digits; a call longer than 99 minutes keeps
/// its full minute count.
String formatCallDuration(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}

/// Builds the subtitle of a call-history row.
///
/// Examples:
/// * `Outgoing · Video · 00:14`
/// * `Incoming · Voice` (the call never connected, so there is no duration)
String formatCallSubtitle({
  required bool outgoing,
  required bool isVideo,
  Duration? duration,
}) {
  final parts = <String>[
    outgoing ? 'Outgoing' : 'Incoming',
    isVideo ? 'Video' : 'Voice',
    if (duration != null) formatCallDuration(duration),
  ];
  return parts.join(' $callMetadataSeparator ');
}
