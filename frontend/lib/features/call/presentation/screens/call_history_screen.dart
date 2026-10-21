import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../conversation/domain/models/conversation_summary.dart';
import '../../../conversation/presentation/providers/conversation_provider.dart';
import '../../domain/models/call_log_entry.dart';
import '../../domain/models/call_state.dart';
import '../call_labels.dart';
import '../providers/call_history_provider.dart';
import '../providers/call_provider.dart';

/// WhatsApp-style "Calls" log: every call placed and received, with unanswered
/// calls highlighted in red and a one-tap call-back.
class CallHistoryScreen extends ConsumerStatefulWidget {
  const CallHistoryScreen({super.key});

  @override
  ConsumerState<CallHistoryScreen> createState() => _CallHistoryScreenState();
}

class _CallHistoryScreenState extends ConsumerState<CallHistoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(callHistoryProvider.notifier).load();
    });
  }

  // â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  // Call back
  // â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  void _callBack(CallLogEntry entry, String me, {required bool isVideo}) {
    if (me.isEmpty) {
      _showCallSnack('Sign in again to return this call.');
      return;
    }

    final convs = ref.read(conversationListProvider).conversations;
    final conv = convs.where((c) => c.id == entry.conversationId).firstOrNull;
    if (conv?.participant.isBlocked ?? false) {
      _showCallSnack('Unblock this contact before starting a call.');
      return;
    }
    if (conv != null && !conv.participant.isActive) {
      _showCallSnack('This account has been deactivated.');
      return;
    }

    final targetUserId = conv?.participant.id ?? entry.otherParty(me);
    if (targetUserId.isEmpty || targetUserId == me) {
      _showCallSnack('This call cannot be returned.');
      return;
    }

    final call = ref.read(callProvider);
    final engaged =
        call.status != CallStatus.idle &&
        call.status != CallStatus.ended &&
        call.status != CallStatus.error;
    if (engaged) {
      if (call.conversationId == entry.conversationId) {
        // The call for this conversation is already running: show it instead
        // of starting a second call.
        context.push('/call/${entry.conversationId}');
      } else {
        _showCallSnack('You are already in a call.');
      }
      return;
    }

    final name = conv?.participant.name ?? 'Unknown';
    ref
        .read(callProvider.notifier)
        .initiateCall(
          conversationId: entry.conversationId,
          targetUserId: targetUserId,
          targetUserName: name,
          isVideo: isVideo,
        );
    context.push('/call/${entry.conversationId}');
  }

  void _showCallSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  // Formatting (device-local time - see note on timestamps)
  // â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String _dayLabel(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(local.year, local.month, local.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return '${local.day} ${_months[local.month - 1]} ${local.year}';
  }

  // â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  // Build
  // â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(callHistoryProvider);
    final me = ref.watch(authNotifierProvider).user?.id;
    final convs = ref.watch(conversationListProvider).conversations;
    final convById = {for (final c in convs) c.id: c};

    return Scaffold(
      backgroundColor: AppTheme.surface,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        title: Text(
          'Calls',
          style: TextStyle(
            color: AppTheme.onSurface,
            fontWeight: FontWeight.bold,
            fontSize: 22,
          ),
        ),
      ),
      body: _buildBody(state, me, convById),
    );
  }

  Widget _buildBody(
    CallHistoryState state,
    String? me,
    Map<String, ConversationSummary> convById,
  ) {
    if (state.isLoading && state.entries.isEmpty) {
      return Center(child: CircularProgressIndicator());
    }
    if (state.errorMessage != null && state.entries.isEmpty) {
      return _StatusNote(
        icon: Icons.error_outline_rounded,
        message: state.errorMessage!,
        onRetry: () => ref.read(callHistoryProvider.notifier).load(),
      );
    }
    if (state.entries.isEmpty) {
      return const _StatusNote(
        icon: Icons.call_rounded,
        message: 'No calls yet.\nCalls you make or receive will show here.',
      );
    }

    final entries = [...state.entries]
      ..sort((a, b) => b.initiatedAt.compareTo(a.initiatedAt));

    final children = <Widget>[];
    String? currentDay;
    for (final entry in entries) {
      final day = _dayLabel(entry.initiatedAt);
      if (day != currentDay) {
        currentDay = day;
        children.add(
          Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              day,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: AppTheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      }
      children.add(
        _CallTile(
          entry: entry,
          me: me,
          convById: convById,
          onCallBack: _callBack,
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => ref.read(callHistoryProvider.notifier).load(),
      child: ListView(children: children),
    );
  }
}

// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
// Single call row
// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class _CallTile extends StatelessWidget {
  final CallLogEntry entry;
  final String? me;
  final Map<String, ConversationSummary> convById;
  final void Function(CallLogEntry, String, {required bool isVideo}) onCallBack;

  const _CallTile({
    required this.entry,
    required this.me,
    required this.convById,
    required this.onCallBack,
  });

  @override
  Widget build(BuildContext context) {
    final currentUserId = me ?? '';
    final conv = convById[entry.conversationId];
    final name = conv?.participant.name ?? 'Unknown';
    final missed = me != null && entry.isMissedFor(me!);
    final outgoing = me != null && entry.isOutgoing(me!);

    final accent = missed ? AppTheme.error : AppTheme.onSurfaceVariant;

    return ListTile(
      tileColor: AppTheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      leading: CircleAvatar(
        radius: 22,
        backgroundColor: AppTheme.primaryContainer,
        child: Text(
          name.isNotEmpty ? name[0].toUpperCase() : '?',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
      ),
      title: Text(
        name,
        style: TextStyle(
          color: AppTheme.onSurface,
          fontWeight: missed ? FontWeight.bold : FontWeight.w500,
        ),
      ),
      subtitle: Row(
        children: [
          Icon(
            missed
                ? Icons.call_missed_rounded
                : (outgoing
                      ? Icons.call_made_rounded
                      : Icons.call_received_rounded),
            size: 15,
            color: accent,
          ),
          SizedBox(width: 4),
          Flexible(
            child: Text(
              formatCallSubtitle(
                outgoing: outgoing,
                isVideo: entry.isVideo,
                duration: entry.duration,
              ),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: accent, fontSize: 12.5),
            ),
          ),
        ],
      ),
      // The trailing column (time + one call-back action) is taller than the
      // height ListTile derives from title/leading; scale it down instead of
      // overflowing on narrow tiles, and keep the natural height compact so
      // scale stays 1.0 in practice.
      trailing: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _fmtTime(entry.initiatedAt),
              style: TextStyle(
                fontSize: 11.5,
                color: AppTheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: 2),
            // Exactly one call action, derived from the persisted `is_video`
            // field. The tile never renders both call types.
            _CallBackButton(
              key: Key('call-type-icon-${entry.id}'),
              icon: entry.isVideo
                  ? Icons.videocam_rounded
                  : Icons.phone_rounded,
              tooltip: entry.isVideo ? 'Video call' : 'Voice call',
              color: AppTheme.primary,
              onPressed: () =>
                  onCallBack(entry, currentUserId, isVideo: entry.isVideo),
            ),
          ],
        ),
      ),
    );
  }

  String _fmtTime(DateTime dt) {
    final local = dt.toLocal();
    final h24 = local.hour;
    final h = h24 % 12 == 0 ? 12 : h24 % 12;
    final ampm = h24 >= 12 ? 'PM' : 'AM';
    final m = local.minute.toString().padLeft(2, '0');
    return '$h:$m $ampm';
  }
}

class _CallBackButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onPressed;

  const _CallBackButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20, color: color),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: 32, minHeight: 32),
    );
  }
}

// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
// Empty / error note
// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class _StatusNote extends StatelessWidget {
  final IconData icon;
  final String message;
  final VoidCallback? onRetry;

  const _StatusNote({required this.icon, required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: AppTheme.outline),
            SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.onSurfaceVariant),
            ),
            if (onRetry != null) ...[
              SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: Text('Retry')),
            ],
          ],
        ),
      ),
    );
  }
}
