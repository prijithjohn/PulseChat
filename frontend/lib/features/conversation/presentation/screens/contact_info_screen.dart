import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/presence/presence_provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../call/domain/models/call_state.dart';
import '../../../call/presentation/providers/call_provider.dart';
import '../../../favourites/presentation/providers/favourites_provider.dart';
import '../../../user/presentation/providers/user_provider.dart';
import '../../domain/models/conversation_summary.dart';
import '../providers/conversation_provider.dart';
import '../providers/message_provider.dart';

/// WhatsApp-style contact profile for a 1-to-1 conversation.
///
/// The screen reuses the existing conversation, call, block and message APIs:
/// voice/video start the real call flow, search opens the conversation-scoped
/// search screen, clear records a per-participant watermark, delete hides the
/// thread only for this account, and block/unblock is persisted remotely.
class ContactInfoScreen extends ConsumerStatefulWidget {
  final String conversationId;

  const ContactInfoScreen({super.key, required this.conversationId});

  @override
  ConsumerState<ContactInfoScreen> createState() => _ContactInfoScreenState();
}

class _ContactInfoScreenState extends ConsumerState<ContactInfoScreen> {
  bool _clearInProgress = false;
  bool _deleteInProgress = false;
  bool _requestedList = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(favouritesProvider.notifier).loadFavourites();
      final conversations = ref.read(conversationListProvider).conversations;
      final exists = conversations.any((c) => c.id == widget.conversationId);
      if (!exists && !_requestedList) {
        _requestedList = true;
        ref.read(conversationListProvider.notifier).loadConversations();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(conversationListProvider);
    final conv = state.conversations
        .where((c) => c.id == widget.conversationId)
        .firstOrNull;
    final busyBlockIds = ref.watch(blockActionsProvider);
    final favourites = ref.watch(favouritesProvider);
    final colorScheme = Theme.of(context).colorScheme;

    if (conv == null) {
      return Scaffold(
        backgroundColor: AppTheme.surface,
        appBar: AppBar(title: const Text('Contact Info')),
        body: Center(
          child: state.isLoading
              ? const CircularProgressIndicator(strokeWidth: 2)
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.person_off_outlined,
                        size: 48,
                        color: colorScheme.outline,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'This contact is no longer available.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: () => context.pop(),
                        child: const Text('Back to chat'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }

    final participant = conv.participant;
    final presence = ref.watch(presenceProvider).statusFor(participant.id);
    final blockBusy = busyBlockIds.contains(participant.id);
    final isFavourite = favourites.isFavourite(participant.id);
    final favouriteBusy = favourites.isBusy(participant.id);
    final canToggleFavourite =
        isFavourite || (participant.isActive && !participant.isBlocked);
    final anyBusy =
        _clearInProgress || _deleteInProgress || blockBusy || favouriteBusy;
    final canCall = participant.isActive && !participant.isBlocked;

    return Scaffold(
      backgroundColor: AppTheme.surface,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        title: const Text('Contact Info'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _ProfileHeader(
            name: participant.name,
            phone: participant.phone,
            isActive: participant.isActive,
            isBlocked: participant.isBlocked,
            presence: presence,
          ),
          const SizedBox(height: 24),
          _ActionRow(
            canCall: canCall,
            onVoice: () => _startCall(conv, isVideo: false),
            onVideo: () => _startCall(conv, isVideo: true),
            onSearch: _openSearch,
          ),
          if (participant.isBlocked) ...[
            const SizedBox(height: 16),
            _BlockedNotice(name: participant.name, onUnblock: _toggleBlock),
          ],
          if (participant.bio != null && participant.bio!.isNotEmpty) ...[
            const SizedBox(height: 16),
            _InfoCard(label: 'About', value: participant.bio!),
          ],
          const SizedBox(height: 20),
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Material(
              color: Colors.transparent,
              child: Column(
                children: [
                  _ContactOptionTile(
                    key: const Key('contact_favourite_toggle'),
                    icon: isFavourite
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    title: isFavourite
                        ? 'Remove from favourites'
                        : 'Add to favourites',
                    subtitle: isFavourite
                        ? 'Shown in your Favourites tab'
                        : !participant.isActive
                        ? 'This account has been deactivated'
                        : participant.isBlocked
                        ? 'Unblock this contact to add a favourite'
                        : 'Find this contact quickly in Chats',
                    iconColor: isFavourite
                        ? AppTheme.warning
                        : canToggleFavourite
                        ? colorScheme.secondary
                        : colorScheme.outline,
                    busy: favouriteBusy,
                    onTap: anyBusy || !canToggleFavourite
                        ? null
                        : () => _toggleFavourite(participant.id, isFavourite),
                  ),
                  const Divider(height: 1),
                  _ContactOptionTile(
                    key: const Key('contact_clear_chat'),
                    icon: Icons.cleaning_services_outlined,
                    title: 'Clear chat',
                    subtitle: 'Remove messages from your copy only',
                    busy: _clearInProgress,
                    onTap: anyBusy ? null : _confirmClear,
                  ),
                  const Divider(height: 1),
                  _ContactOptionTile(
                    key: const Key('contact_block_toggle'),
                    icon: participant.isBlocked
                        ? Icons.lock_open_rounded
                        : Icons.block_rounded,
                    title: participant.isBlocked
                        ? 'Unblock contact'
                        : 'Block contact',
                    subtitle: participant.isBlocked
                        ? 'Restore calls and messages'
                        : 'Stop calls and messages from this contact',
                    iconColor: participant.isBlocked
                        ? colorScheme.onSurfaceVariant
                        : colorScheme.error,
                    busy: blockBusy,
                    onTap: anyBusy ? null : _toggleBlock,
                  ),
                  const Divider(height: 1),
                  _ContactOptionTile(
                    key: const Key('contact_delete_chat'),
                    icon: Icons.delete_outline_rounded,
                    title: 'Delete chat',
                    subtitle: 'Remove this conversation from your Chats list',
                    iconColor: colorScheme.error,
                    titleColor: colorScheme.error,
                    busy: _deleteInProgress,
                    onTap: anyBusy ? null : _confirmDelete,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleFavourite(String userId, bool isFavourite) async {
    final error = await ref
        .read(favouritesProvider.notifier)
        .setFavourite(userId, favourite: !isFavourite);
    if (!mounted) return;

    if (error != null) {
      _showSnack(error);
      return;
    }
    _showSnack(
      isFavourite ? 'Removed from favourites.' : 'Added to favourites.',
    );
  }

  String? _conversationIdOrNull() {
    final exists = ref
        .read(conversationListProvider)
        .conversations
        .any((c) => c.id == widget.conversationId);
    return exists ? widget.conversationId : null;
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _openSearch() {
    context.push('/conversations/${widget.conversationId}/search');
  }

  void _startCall(ConversationSummary conv, {required bool isVideo}) {
    final participant = conv.participant;
    if (participant.isBlocked) {
      _showSnack('Unblock this contact before starting a call.');
      return;
    }
    if (!participant.isActive) {
      _showSnack('This account has been deactivated.');
      return;
    }

    final call = ref.read(callProvider);
    final engaged =
        call.status != CallStatus.idle &&
        call.status != CallStatus.ended &&
        call.status != CallStatus.error;
    if (engaged) {
      if (call.conversationId == widget.conversationId) {
        // Returning to the call that is already running is not a new call.
        context.push('/call/${widget.conversationId}');
      } else {
        _showSnack('You are already in a call.');
      }
      return;
    }

    // initiateCall() switches to `calling` synchronously, so a rapid second
    // tap is rejected by the guard above before another call is created.
    ref
        .read(callProvider.notifier)
        .initiateCall(
          conversationId: widget.conversationId,
          targetUserId: participant.id,
          targetUserName: participant.name,
          isVideo: isVideo,
        );
    context.push('/call/${widget.conversationId}');
  }

  Future<void> _confirmClear() async {
    final conversationId = _conversationIdOrNull();
    if (conversationId == null) return;
    final name = ref
        .read(conversationListProvider)
        .conversations
        .firstWhere((c) => c.id == conversationId)
        .participant
        .name;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear chat?'),
        content: Text(
          'This removes the messages in this chat for you only. '
          '$name keeps their copy of the conversation. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm_clear_chat'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _clearInProgress = true);
    final error = await ref
        .read(messageNotifierProvider.notifier)
        .clearChat(conversationId);
    if (!mounted) return;
    setState(() => _clearInProgress = false);

    if (error != null) {
      _showSnack(error);
    } else {
      _showSnack('Chat cleared.');
    }
  }

  Future<void> _confirmDelete() async {
    final conversationId = _conversationIdOrNull();
    if (conversationId == null) return;
    final name = ref
        .read(conversationListProvider)
        .conversations
        .firstWhere((c) => c.id == conversationId)
        .participant
        .name;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete chat?'),
        content: Text(
          'This removes the conversation with $name from your Chats list. '
          '$name keeps their copy, and the chat reappears if they message '
          'you again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm_delete_chat'),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _deleteInProgress = true);
    final deleted = await ref
        .read(conversationListProvider.notifier)
        .deleteConversation(conversationId);
    if (!mounted) return;
    setState(() => _deleteInProgress = false);

    if (!deleted) {
      _showSnack('Could not delete this chat. Please try again.');
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Chat deleted.')));
    context.go('/');
  }

  Future<void> _toggleBlock() async {
    final conversationId = _conversationIdOrNull();
    if (conversationId == null) return;
    final participant = ref
        .read(conversationListProvider)
        .conversations
        .firstWhere((c) => c.id == conversationId)
        .participant;
    final blocking = !participant.isBlocked;

    if (blocking) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Block contact?'),
          content: Text(
            '${participant.name} will not be able to call or message you. '
            'You can unblock them at any time.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const Key('confirm_block_contact'),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(ctx).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Block'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final error = await ref
        .read(blockActionsProvider.notifier)
        .setBlocked(participant.id, blocked: blocking);
    if (!mounted) return;

    if (error != null) {
      _showSnack(error);
      return;
    }
    ref
        .read(conversationListProvider.notifier)
        .setConversationBlocked(conversationId, blocking);
    _showSnack(blocking ? 'Contact blocked.' : 'Contact unblocked.');
  }
}

class _ProfileHeader extends StatelessWidget {
  final String name;
  final String phone;
  final bool isActive;
  final bool isBlocked;
  final PresenceStatus presence;

  const _ProfileHeader({
    required this.name,
    required this.phone,
    required this.isActive,
    required this.isBlocked,
    required this.presence,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final statusLabel = isBlocked
        ? 'Blocked'
        : !isActive
        ? 'Deactivated account'
        : switch (presence) {
            PresenceStatus.online => 'Online',
            PresenceStatus.inCall => 'In a call',
            PresenceStatus.offline => 'Offline',
          };
    final statusColor = isBlocked
        ? colorScheme.error
        : !isActive
        ? colorScheme.onSurfaceVariant
        : presenceColor(presence);

    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            CircleAvatar(
              radius: 46,
              backgroundColor: isActive
                  ? AppTheme.primaryContainer
                  : colorScheme.outlineVariant,
              child: Text(
                name.isNotEmpty ? name[0].toUpperCase() : '?',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 34,
                ),
              ),
            ),
            if (isActive && !isBlocked)
              Positioned(
                bottom: 3,
                right: 3,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: presenceColor(presence),
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.surface, width: 2.5),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          name,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          phone,
          textAlign: TextAlign.center,
          style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 14),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            statusLabel,
            style: TextStyle(
              color: statusColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _ActionRow extends StatelessWidget {
  final bool canCall;
  final VoidCallback onVoice;
  final VoidCallback onVideo;
  final VoidCallback onSearch;

  const _ActionRow({
    required this.canCall,
    required this.onVoice,
    required this.onVideo,
    required this.onSearch,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ContactAction(
              actionKey: const Key('contact_voice_call'),
              icon: Icons.phone_rounded,
              label: 'Voice',
              enabled: canCall,
              onTap: onVoice,
            ),
          ),
          Expanded(
            child: _ContactAction(
              actionKey: const Key('contact_video_call'),
              icon: Icons.videocam_rounded,
              label: 'Video',
              enabled: canCall,
              onTap: onVideo,
            ),
          ),
          Expanded(
            child: _ContactAction(
              actionKey: const Key('contact_search'),
              icon: Icons.search_rounded,
              label: 'Search',
              enabled: true,
              onTap: onSearch,
            ),
          ),
        ],
      ),
    );
  }
}

class _ContactAction extends StatelessWidget {
  final Key actionKey;
  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  const _ContactAction({
    required this.actionKey,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = enabled ? colorScheme.secondary : colorScheme.outline;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: InkWell(
        key: actionKey,
        borderRadius: BorderRadius.circular(14),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 22, color: color),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: enabled
                      ? colorScheme.onSurface
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BlockedNotice extends StatelessWidget {
  final String name;
  final VoidCallback onUnblock;

  const _BlockedNotice({required this.name, required this.onUnblock});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.block_rounded, size: 18, color: colorScheme.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$name is blocked. Unblock to call or message.',
              style: TextStyle(fontSize: 12.5, color: colorScheme.onSurface),
            ),
          ),
          TextButton(onPressed: onUnblock, child: const Text('Unblock')),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final String label;
  final String value;

  const _InfoCard({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(fontSize: 14, color: colorScheme.onSurface),
          ),
        ],
      ),
    );
  }
}

class _ContactOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color? iconColor;
  final Color? titleColor;
  final bool busy;
  final VoidCallback? onTap;

  const _ContactOptionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.iconColor,
    this.titleColor,
    this.busy = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: iconColor ?? colorScheme.onSurfaceVariant),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: titleColor ?? colorScheme.onSurface,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
      ),
      trailing: busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              Icons.chevron_right_rounded,
              color: colorScheme.onSurfaceVariant,
            ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    );
  }
}
