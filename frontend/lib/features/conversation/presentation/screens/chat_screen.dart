import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../call/presentation/providers/call_provider.dart';
import '../../domain/models/message_model.dart';
import '../providers/conversation_provider.dart';
import '../providers/message_provider.dart';

// ──────────────────────────────────────────────────────────────────────────────
// Chat Screen — Phase 5 realtime 1-to-1 messaging
// ──────────────────────────────────────────────────────────────────────────────

class ChatScreen extends ConsumerStatefulWidget {
  final String conversationId;

  const ChatScreen({super.key, required this.conversationId});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with WidgetsBindingObserver {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();
  Timer? _typingTimer;
  bool _isTyping = false;
  bool _showScrollToBottom = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _messageNotifier = ref.read(messageNotifierProvider.notifier);
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(messageNotifierProvider.notifier)
          .initConversation(widget.conversationId);
    });
  }

  @override
  void didUpdateWidget(covariant ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId == widget.conversationId) return;
    ref
        .read(messageNotifierProvider.notifier)
        .leaveConversation(oldWidget.conversationId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(messageNotifierProvider.notifier)
          .initConversation(widget.conversationId);
    });
  }

  MessageNotifier? _messageNotifier;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _typingTimer?.cancel();
    _messageNotifier?.leaveConversation(widget.conversationId);
    _textController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  // ── Scroll to bottom ─────────────────────────────────────────────────────────

  void _scrollToBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      if (animate) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      } else {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  // ── Pagination: load older on top scroll ─────────────────────────────────────

  void _onScroll() {
    if (_scrollController.position.pixels <= 80) {
      ref
          .read(messageNotifierProvider.notifier)
          .loadOlderMessages(widget.conversationId);
    }
    final distanceFromBottom =
        _scrollController.position.maxScrollExtent -
        _scrollController.position.pixels;
    final shouldShow = distanceFromBottom > 300;
    if (shouldShow != _showScrollToBottom) {
      setState(() => _showScrollToBottom = shouldShow);
    }
  }

  // ── Typing indicator logic ────────────────────────────────────────────────────

  void _onTextChanged(String value) {
    final notifier = ref.read(messageNotifierProvider.notifier);
    if (value.isNotEmpty && !_isTyping) {
      _isTyping = true;
      notifier.sendTypingStarted(widget.conversationId);
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 2), () {
      if (_isTyping) {
        _isTyping = false;
        notifier.sendTypingStopped(widget.conversationId);
      }
    });
  }

  // ── Send ─────────────────────────────────────────────────────────────────────

  void _sendMessage() {
    final body = _textController.text.trim();
    if (body.isEmpty) return;
    _textController.clear();
    _isTyping = false;
    _typingTimer?.cancel();
    ref
        .read(messageNotifierProvider.notifier)
        .sendTypingStopped(widget.conversationId);

    final authState = ref.read(authNotifierProvider);
    final userId = authState.user?.id ?? '';

    ref
        .read(messageNotifierProvider.notifier)
        .sendMessage(
          conversationId: widget.conversationId,
          body: body,
          currentUserId: userId,
        );

    _scrollToBottom();
  }

  void _startCall({required bool isVideo}) {
    final convState = ref.read(conversationListProvider);
    final conv = convState.conversations
        .where((c) => c.id == widget.conversationId)
        .firstOrNull;
    if (conv == null) return;

    ref
        .read(callProvider.notifier)
        .initiateCall(
          conversationId: widget.conversationId,
          targetUserId: conv.participant.id,
          targetUserName: conv.participant.name,
          isVideo: isVideo,
        );
    context.push('/call/${widget.conversationId}');
  }

  // ──────────────────────────────────────────────────────────────────────────────
  // Build
  // ──────────────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final messageMap = ref.watch(messageNotifierProvider);
    final msgState =
        messageMap[widget.conversationId] ?? const MessageListState();
    final authState = ref.watch(authNotifierProvider);
    final currentUserId = authState.user?.id ?? '';

    // Conversation header info
    final convState = ref.watch(conversationListProvider);
    final conv = convState.conversations
        .where((c) => c.id == widget.conversationId)
        .firstOrNull;
    final participantName = conv?.participant.name ?? 'Chat';
    final participantPhone = conv?.participant.phone ?? '';
    final isActive = conv?.participant.isActive ?? true;

    // Auto-scroll when new messages arrive
    ref.listen<Map<String, MessageListState>>(messageNotifierProvider, (
      prev,
      next,
    ) {
      final prevCount = prev?[widget.conversationId]?.messages.length ?? 0;
      final nextCount = next[widget.conversationId]?.messages.length ?? 0;
      if (prevCount < nextCount) {
        _scrollToBottom();
      }
    });

    return Scaffold(
      backgroundColor: AppTheme.surface,
      appBar: _ChatAppBar(
        name: participantName,
        phone: isActive ? participantPhone : 'Deactivated Account',
        isActive: isActive,
        peerOnline: msgState.peerOnline,
        isTyping: msgState.isTyping,
        onBack: () => context.pop(),
        onVoiceCall: () => _startCall(isVideo: false),
        onVideoCall: () => _startCall(isVideo: true),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // ── Message list ───────────────────────────────────────────────
            Expanded(
              child: Stack(
                children: [
                  _MessageList(
                    messages: msgState.messages,
                    currentUserId: currentUserId,
                    isLoading: msgState.isLoading,
                    hasMore: msgState.hasMore,
                    errorMessage: msgState.errorMessage,
                    scrollController: _scrollController,
                    onRetry: () => ref
                        .read(messageNotifierProvider.notifier)
                        .loadMessages(widget.conversationId),
                  ),
                  if (_showScrollToBottom)
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: FloatingActionButton.small(
                        key: const Key('scroll_to_bottom_btn'),
                        heroTag: 'chat_scroll_to_bottom',
                        onPressed: () => _scrollToBottom(),
                        backgroundColor: AppTheme.secondary,
                        foregroundColor: Colors.white,
                        child: const Icon(Icons.keyboard_arrow_down_rounded),
                      ),
                    ),
                ],
              ),
            ),

            // ── Typing indicator ───────────────────────────────────────────
            if (msgState.isTyping) const _TypingBubble(),

            // ── Send error ─────────────────────────────────────────────────
            if (msgState.sendError != null)
              _SendErrorBanner(
                message: msgState.sendError!,
                onDismiss: () => ref
                    .read(messageNotifierProvider.notifier)
                    .clearSendError(widget.conversationId),
              ),

            // ── Input bar ──────────────────────────────────────────────────
            _MessageInputBar(
              controller: _textController,
              focusNode: _focusNode,
              isSending: msgState.sendStatus == MessageSendStatus.sending,
              onChanged: _onTextChanged,
              onSend: _sendMessage,
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// AppBar
// ──────────────────────────────────────────────────────────────────────────────

class _ChatAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String name;
  final String phone;
  final bool isActive;
  final bool peerOnline;
  final bool isTyping;
  final VoidCallback onBack;
  final VoidCallback onVoiceCall;
  final VoidCallback onVideoCall;

  const _ChatAppBar({
    required this.name,
    required this.phone,
    required this.isActive,
    required this.peerOnline,
    required this.isTyping,
    required this.onBack,
    required this.onVoiceCall,
    required this.onVideoCall,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: AppTheme.surface,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.onSurface),
        onPressed: onBack,
      ),
      title: Row(
        children: [
          // Avatar with online dot
          Stack(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: AppTheme.primaryContainer,
                child: Text(
                  name.isNotEmpty ? name[0].toUpperCase() : '?',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              if (peerOnline)
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: const Color(0xFF22C55E),
                      shape: BoxShape.circle,
                      border: Border.all(color: AppTheme.surface, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    color: AppTheme.onSurface,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  isTyping ? 'typing…' : (peerOnline ? 'online' : phone),
                  style: TextStyle(
                    color: isTyping
                        ? AppTheme.secondary
                        : (isActive
                              ? AppTheme.onSurfaceVariant
                              : AppTheme.error),
                    fontSize: 12,
                    fontStyle: isTyping ? FontStyle.italic : FontStyle.normal,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        if (isActive) ...[
          IconButton(
            icon: const Icon(Icons.phone_rounded, color: AppTheme.onSurface),
            tooltip: 'Voice Call',
            onPressed: onVoiceCall,
          ),
          IconButton(
            icon: const Icon(Icons.videocam_rounded, color: AppTheme.onSurface),
            tooltip: 'Video Call',
            onPressed: onVideoCall,
          ),
        ],
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Divider(
          height: 1,
          color: AppTheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// Message list
// ──────────────────────────────────────────────────────────────────────────────

class _MessageList extends StatelessWidget {
  final List<MessageModel> messages;
  final String currentUserId;
  final bool isLoading;
  final bool hasMore;
  final String? errorMessage;
  final ScrollController scrollController;
  final VoidCallback onRetry;

  const _MessageList({
    required this.messages,
    required this.currentUserId,
    required this.isLoading,
    required this.hasMore,
    required this.errorMessage,
    required this.scrollController,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading && messages.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }

    if (errorMessage != null && messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_outlined,
                size: 48,
                color: AppTheme.onSurfaceVariant.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 12),
              Text(
                errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppTheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (messages.isEmpty) {
      return const _EmptyState();
    }

    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: messages.length + (hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        // Load-more indicator at top
        if (hasMore && index == 0) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final msgIndex = hasMore ? index - 1 : index;
        final msg = messages[msgIndex];
        final isSelf = msg.senderId == currentUserId;

        // Date separator
        final showDate =
            msgIndex == 0 ||
            !_isSameDay(messages[msgIndex - 1].createdAt, msg.createdAt);

        return Column(
          children: [
            if (showDate) _DateSeparator(date: msg.createdAt),
            _MessageBubble(message: msg, isSelf: isSelf),
          ],
        );
      },
    );
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// Empty state
// ──────────────────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppTheme.surfaceContainerHighest,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.chat_bubble_outline_rounded,
              size: 40,
              color: AppTheme.secondary.withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'No messages yet',
            style: TextStyle(
              color: AppTheme.onSurfaceVariant,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Send the first message below',
            style: TextStyle(color: AppTheme.onSurfaceVariant, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// Date separator
// ──────────────────────────────────────────────────────────────────────────────

class _DateSeparator extends StatelessWidget {
  final DateTime date;

  const _DateSeparator({required this.date});

  String _label() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(date.year, date.month, date.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    const monthNames = [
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
    return '${date.day} ${monthNames[date.month - 1]} ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          const Expanded(child: Divider(color: AppTheme.outlineVariant)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              _label(),
              style: const TextStyle(
                fontSize: 11,
                color: AppTheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const Expanded(child: Divider(color: AppTheme.outlineVariant)),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// Message bubble
// ──────────────────────────────────────────────────────────────────────────────

class _MessageBubble extends StatelessWidget {
  final MessageModel message;
  final bool isSelf;

  const _MessageBubble({required this.message, required this.isSelf});

  @override
  Widget build(BuildContext context) {
    final isDeleted = message.isDeleted;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: isSelf
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isSelf) const SizedBox(width: 4),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.72,
            ),
            child: GestureDetector(
              onLongPress: isSelf && !isDeleted
                  ? () => _showMessageOptions(context)
                  : null,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: isSelf
                      ? AppTheme.secondary
                      : AppTheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18),
                    topRight: const Radius.circular(18),
                    bottomLeft: Radius.circular(isSelf ? 18 : 4),
                    bottomRight: Radius.circular(isSelf ? 4 : 18),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      isDeleted ? '🚫 Message deleted' : message.body,
                      style: TextStyle(
                        color: isDeleted
                            ? (isSelf
                                  ? Colors.white54
                                  : AppTheme.onSurfaceVariant)
                            : (isSelf ? Colors.white : AppTheme.onSurface),
                        fontSize: 15,
                        fontStyle: isDeleted
                            ? FontStyle.italic
                            : FontStyle.normal,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatTime(message.createdAt),
                          style: TextStyle(
                            fontSize: 10,
                            color: isSelf
                                ? Colors.white60
                                : AppTheme.onSurfaceVariant,
                          ),
                        ),
                        if (isSelf) ...[
                          const SizedBox(width: 4),
                          _StatusTick(status: message.status),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (isSelf) const SizedBox(width: 4),
        ],
      ),
    );
  }

  void _showMessageOptions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy text'),
              onTap: () {
                Clipboard.setData(ClipboardData(text: message.body));
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Copied to clipboard')),
                );
              },
            ),
            // Delete option (Phase 5 scope)
            Consumer(
              builder: (context, ref, _) => ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: AppTheme.error,
                ),
                title: const Text(
                  'Delete message',
                  style: TextStyle(color: AppTheme.error),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmDelete(context, ref);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              ref
                  .read(messageNotifierProvider.notifier)
                  .deleteMessage(message.conversationId, message.id);
            },
            style: TextButton.styleFrom(foregroundColor: AppTheme.error),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// Read/delivery tick indicator
// ──────────────────────────────────────────────────────────────────────────────

class _StatusTick extends StatelessWidget {
  final String status;

  const _StatusTick({required this.status});

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case 'read':
        return const Icon(
          Icons.done_all_rounded,
          size: 14,
          color: Color(0xFF93C5FD), // light blue
        );
      case 'delivered':
        return Icon(
          Icons.done_all_rounded,
          size: 14,
          color: Colors.white.withValues(alpha: 0.7),
        );
      default: // sent / optimistic
        return Icon(
          Icons.done_rounded,
          size: 14,
          color: Colors.white.withValues(alpha: 0.5),
        );
    }
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// Typing bubble
// ──────────────────────────────────────────────────────────────────────────────

class _TypingBubble extends StatefulWidget {
  const _TypingBubble();

  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(left: 16, bottom: 4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppTheme.surfaceContainerHigh,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(4),
              bottomRight: Radius.circular(18),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(3, (i) {
              return AnimatedBuilder(
                animation: _ctrl,
                builder: (_, child) {
                  final delay = i * 0.3;
                  final val = ((_ctrl.value + delay) % 1.0);
                  final offset = val < 0.5 ? val * 2 : (1 - val) * 2;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Transform.translate(
                      offset: Offset(0, -4 * offset),
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: AppTheme.onSurfaceVariant.withValues(
                            alpha: 0.5,
                          ),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  );
                },
              );
            }),
          ),
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// Send error banner
// ──────────────────────────────────────────────────────────────────────────────

class _SendErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onDismiss;

  const _SendErrorBanner({required this.message, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppTheme.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppTheme.error, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: AppTheme.error, fontSize: 12),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 16, color: AppTheme.error),
            onPressed: onDismiss,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// Message input bar
// ──────────────────────────────────────────────────────────────────────────────

class _MessageInputBar extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isSending;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend;

  const _MessageInputBar({
    required this.controller,
    required this.focusNode,
    required this.isSending,
    required this.onChanged,
    required this.onSend,
  });

  @override
  State<_MessageInputBar> createState() => _MessageInputBarState();
}

class _MessageInputBarState extends State<_MessageInputBar> {
  int _charCount = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(() {
      setState(() {
        _charCount = widget.controller.text.length;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final remaining = 144 - _charCount;
    final isOverLimit = remaining < 0;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(
          top: BorderSide(
            color: AppTheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Text field
          Expanded(
            child: Container(
              constraints: const BoxConstraints(maxHeight: 120),
              decoration: BoxDecoration(
                color: AppTheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: isOverLimit
                      ? AppTheme.error
                      : AppTheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: CallbackShortcuts(
                      bindings: {
                        const SingleActivator(
                          LogicalKeyboardKey.enter,
                          shift: false,
                          control: false,
                          alt: false,
                          meta: false,
                        ): widget.onSend,
                      },
                      child: TextField(
                        controller: widget.controller,
                        focusNode: widget.focusNode,
                        maxLines: null,
                        maxLength: 144,
                        buildCounter: (
                          _, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => null, // hide default counter
                        style: const TextStyle(
                          color: AppTheme.onSurface,
                          fontSize: 15,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'Message',
                          hintStyle: TextStyle(
                            color: AppTheme.onSurfaceVariant,
                          ),
                          contentPadding: EdgeInsets.fromLTRB(16, 10, 8, 10),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                        ),
                        onChanged: widget.onChanged,
                        textInputAction: TextInputAction.newline,
                      ),
                    ),
                  ),
                  // Char counter hint when near limit
                  if (_charCount > 100)
                    Padding(
                      padding: const EdgeInsets.only(right: 8, bottom: 10),
                      child: Text(
                        '$remaining',
                        style: TextStyle(
                          fontSize: 11,
                          color: isOverLimit
                              ? AppTheme.error
                              : AppTheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Send button
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            child: Material(
              color: (_charCount == 0 || isOverLimit)
                  ? AppTheme.surfaceContainerHighest
                  : AppTheme.secondary,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: (widget.isSending || _charCount == 0 || isOverLimit)
                    ? null
                    : widget.onSend,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: widget.isSending
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          Icons.send_rounded,
                          size: 22,
                          color: (_charCount == 0 || isOverLimit)
                              ? AppTheme.onSurfaceVariant
                              : Colors.white,
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
