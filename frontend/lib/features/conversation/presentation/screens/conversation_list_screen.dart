import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/presence/presence_provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../favourites/presentation/widgets/favourites_pane.dart';
import '../../domain/models/conversation_summary.dart';
import '../providers/conversation_provider.dart';

class ConversationListScreen extends ConsumerStatefulWidget {
  const ConversationListScreen({super.key});

  @override
  ConsumerState<ConversationListScreen> createState() =>
      _ConversationListScreenState();
}

class _ConversationListScreenState
    extends ConsumerState<ConversationListScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(conversationListProvider.notifier).loadConversations();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _confirmDeleteConversation(
    BuildContext context,
    ConversationSummary conv,
  ) {
    showDialog(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceContainerLowest,
          title: Text('Delete Conversation'),
          content: Text(
            'Are you sure you want to remove this 1-to-1 conversation with ${conv.participant.name} from your list?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.error,
                foregroundColor: Colors.white,
                minimumSize: Size(80, 36),
              ),
              onPressed: () async {
                Navigator.pop(dialogCtx);
                final success = await ref
                    .read(conversationListProvider.notifier)
                    .deleteConversation(conv.id);
                if (context.mounted && success) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Conversation removed.')),
                  );
                }
              },
              child: Text('Delete'),
            ),
          ],
        );
      },
    );
  }

  /// Renders [dt] in the device's local timezone.
  ///
  /// Timestamps arrive from the backend as UTC instants; formatting them
  /// directly would display UTC wall-clock time instead of the user's local
  /// (e.g. IST) time.
  String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final diff = today.difference(day).inDays;

    if (diff == 0) {
      final h24 = local.hour;
      final hour = h24 % 12 == 0 ? 12 : h24 % 12;
      final ampm = h24 >= 12 ? 'PM' : 'AM';
      final min = local.minute.toString().padLeft(2, '0');
      return '$hour:$min $ampm';
    } else if (diff == 1) {
      return 'Yesterday';
    } else {
      return '${local.month}/${local.day}';
    }
  }

  String _previewText(ConversationSummary conv, String? currentUserId) {
    if (!conv.participant.isActive) return 'Deactivated account';
    final last = conv.lastMessage;
    if (last == null) return 'Say hi \u{1F44B}';
    if (last.isDeleted) return 'Message deleted';
    final isMine = currentUserId != null && last.senderId == currentUserId;
    return isMine ? 'You: ${last.body}' : last.body;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(conversationListProvider);
    final user = ref.watch(authNotifierProvider).user;
    final presence = ref.watch(presenceProvider);
    final conversations = state.filteredConversations;
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    final width = MediaQuery.sizeOf(context).width;
    final compactFab = width < 260;
    final fabBackgroundColor = isDark
        ? colorScheme.secondaryContainer
        : colorScheme.secondary;
    final fabForegroundColor = isDark
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSecondary;

    return Scaffold(
      backgroundColor: AppTheme.surface,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        title: Text(
          'Chats',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppTheme.onSurface,
            fontWeight: FontWeight.bold,
            fontSize: 22,
          ),
        ),
        actions: [
          if (width >= 160)
            IconButton(
              icon: Icon(Icons.call_rounded, color: AppTheme.onSurfaceVariant),
              tooltip: 'Calls',
              onPressed: () => context.push('/call-history'),
            ),
          if (width >= 220)
            InkWell(
              onTap: () => context.push('/profile'),
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: AppTheme.primary,
                  child: Text(
                    (user?.name.isNotEmpty ?? false)
                        ? user!.name[0].toUpperCase()
                        : 'U',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          // Search Field
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              controller: _searchController,
              onChanged: (val) => ref
                  .read(conversationListProvider.notifier)
                  .setSearchQuery(val),
              decoration: InputDecoration(
                hintText: 'Search conversations or contacts...',
                prefixIcon: Icon(Icons.search, size: 20),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          ref
                              .read(conversationListProvider.notifier)
                              .setSearchQuery('');
                        },
                      )
                    : null,
                contentPadding: EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),

          // Filter Segment Tabs
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Container(
              padding: EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppTheme.surfaceContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                children: [
                  _buildFilterTab(
                    tabKey: const Key('chats_tab_all'),
                    label: 'All Chats',
                    filter: ConversationFilter.all,
                    current: state.filter,
                  ),
                  _buildFilterTab(
                    tabKey: const Key('chats_tab_unread'),
                    label: 'Unread',
                    filter: ConversationFilter.unread,
                    current: state.filter,
                  ),
                  _buildFilterTab(
                    tabKey: const Key('chats_tab_favourites'),
                    label: 'Favourites',
                    filter: ConversationFilter.favourites,
                    current: state.filter,
                  ),
                ],
              ),
            ),
          ),

          SizedBox(height: 8),

          // Conversation List / Favourites
          Expanded(
            child: state.filter == ConversationFilter.favourites
                ? FavouritesPane(searchQuery: state.searchQuery)
                : RefreshIndicator(
                    onRefresh: () => ref
                        .read(conversationListProvider.notifier)
                        .loadConversations(),
                    child: _buildBody(state, conversations, presence, user?.id),
                  ),
          ),
        ],
      ),
      floatingActionButton: compactFab
          ? FloatingActionButton(
              key: const Key('new_chat_fab'),
              tooltip: 'New Chat',
              // The light `secondary` fill is too bright against the dark
              // inbox surfaces, so dark mode uses the darker secondary
              // container and its paired on-colour. Light mode keeps the
              // existing brand fill.
              backgroundColor: fabBackgroundColor,
              foregroundColor: fabForegroundColor,
              onPressed: () => context.push('/discovery'),
              child: const Icon(Icons.add),
            )
          : FloatingActionButton.extended(
              key: const Key('new_chat_fab'),
              backgroundColor: fabBackgroundColor,
              foregroundColor: fabForegroundColor,
              icon: const Icon(Icons.add),
              label: const Text('New Chat'),
              onPressed: () => context.push('/discovery'),
            ),
    );
  }

  Widget _buildFilterTab({
    required Key tabKey,
    required String label,
    required ConversationFilter filter,
    required ConversationFilter current,
  }) {
    final isSelected = filter == current;
    return Expanded(
      child: GestureDetector(
        key: tabKey,
        onTap: () =>
            ref.read(conversationListProvider.notifier).setFilter(filter),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? AppTheme.surfaceContainerLowest
                : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected
                    ? AppTheme.primary
                    : AppTheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    ConversationListState state,
    List<ConversationSummary> conversations,
    PresenceState presence,
    String? currentUserId,
  ) {
    if (state.isLoading && state.conversations.isEmpty) {
      return Center(child: CircularProgressIndicator());
    }

    if (state.errorMessage != null && state.conversations.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 48, color: AppTheme.error),
              SizedBox(height: 12),
              Text(
                state.errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.error),
              ),
              SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => ref
                    .read(conversationListProvider.notifier)
                    .loadConversations(),
                child: Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (conversations.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceContainerHigh,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.mark_chat_read_outlined,
                  size: 32,
                  color: AppTheme.outline,
                ),
              ),
              SizedBox(height: 16),
              Text(
                state.filter == ConversationFilter.unread
                    ? 'All Caught Up'
                    : 'No Conversations Yet',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.onSurface,
                ),
              ),
              SizedBox(height: 6),
              Text(
                state.filter == ConversationFilter.unread
                    ? 'No unread conversation threads.'
                    : 'Start a chat with someone you know to begin messaging.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: 16),
              ElevatedButton.icon(
                key: Key('start_chat_btn'),
                onPressed: () => context.push('/discovery'),
                icon: Icon(Icons.chat_bubble_outline, size: 16),
                label: Text('Start a chat'),
                style: ElevatedButton.styleFrom(minimumSize: Size(160, 40)),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: conversations.length,
      separatorBuilder: (context, index) => SizedBox(height: 8),
      itemBuilder: (context, index) {
        final conv = conversations[index];
        final participant = conv.participant;
        final name = participant.name;
        final isActive = participant.isActive;
        final presenceStatus = presence.statusFor(participant.id);
        final isUnread = conv.unreadCount > 0;
        final preview = _previewText(conv, currentUserId);

        return Dismissible(
          key: Key(conv.id),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              color: AppTheme.error,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Icon(Icons.delete_outline, color: Colors.white),
                SizedBox(width: 8),
                Text(
                  'Delete',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          confirmDismiss: (_) async {
            _confirmDeleteConversation(context, conv);
            return false;
          },
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => context.push('/conversations/${conv.id}'),
            onLongPress: () => _confirmDeleteConversation(context, conv),
            child: Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.02),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Stack(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: isActive
                            ? AppTheme.primaryContainer
                            : AppTheme.outlineVariant,
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      if (isActive)
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: presenceColor(presenceStatus),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppTheme.surfaceContainerLowest,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: isActive
                                      ? AppTheme.onSurface
                                      : AppTheme.onSurfaceVariant,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                _formatTimestamp(conv.lastActivityAt),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: conv.unreadCount > 0
                                      ? AppTheme.secondary
                                      : AppTheme.onSurfaceVariant,
                                  fontWeight: conv.unreadCount > 0
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                preview,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: isUnread
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                  color: isUnread
                                      ? AppTheme.onSurface
                                      : AppTheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (conv.unreadCount > 0)
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.secondary,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${conv.unreadCount}',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
