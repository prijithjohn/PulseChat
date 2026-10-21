import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../call/presentation/providers/call_provider.dart';
import '../../../conversation/presentation/providers/conversation_provider.dart';
import '../../../favourites/presentation/providers/favourites_provider.dart';
import '../../domain/models/user_search_result.dart';
import '../providers/user_provider.dart';

class UserDiscoveryScreen extends ConsumerStatefulWidget {
  const UserDiscoveryScreen({super.key});

  @override
  ConsumerState<UserDiscoveryScreen> createState() =>
      _UserDiscoveryScreenState();
}

class _UserDiscoveryScreenState extends ConsumerState<UserDiscoveryScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(favouritesProvider.notifier).loadFavourites();
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(Duration(milliseconds: 250), () {
      if (!mounted) return;
      if (value.trim().isNotEmpty) {
        ref.read(discoveryNotifierProvider.notifier).search(value.trim());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final discoveryState = ref.watch(discoveryNotifierProvider);
    final favourites = ref.watch(favouritesProvider);

    return Scaffold(
      appBar: AppBar(title: Text('New Chat')),
      body: Column(
        children: [
          // Unified Search Field
          Padding(
            padding: EdgeInsets.all(16),
            child: TextField(
              controller: _searchController,
              keyboardType: TextInputType.text,
              decoration: InputDecoration(
                hintText: 'Search by name or phone number',
                prefixIcon: Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          ref
                              .read(discoveryNotifierProvider.notifier)
                              .search('');
                        },
                      )
                    : null,
              ),
              onChanged: _onSearchChanged,
              onSubmitted: _onSearchChanged,
            ),
          ),

          // Results Section
          Expanded(
            child: discoveryState.isLoading
                ? Center(child: CircularProgressIndicator())
                : discoveryState.error != null
                ? Center(
                    child: Text(
                      'Search could not be completed. Please try again.',
                      style: TextStyle(color: AppTheme.error),
                    ),
                  )
                : discoveryState.query.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.person_search,
                          size: 64,
                          color: AppTheme.outlineVariant,
                        ),
                        SizedBox(height: 12),
                        Text(
                          'Search for people by name or phone number',
                          style: TextStyle(
                            color: AppTheme.onSurfaceVariant,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  )
                : discoveryState.results.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.search_off,
                          size: 56,
                          color: AppTheme.outlineVariant,
                        ),
                        SizedBox(height: 12),
                        Text(
                          'No matching users found',
                          style: TextStyle(
                            color: AppTheme.onSurfaceVariant,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    itemCount: discoveryState.results.length,
                    separatorBuilder: (context, index) => SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final user = discoveryState.results[index];
                      return _buildUserCard(user, favourites);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildUserCard(UserSearchResult user, FavouritesState favourites) {
    final isFellowUser = !user.isActive;
    final colorScheme = Theme.of(context).colorScheme;
    final canChat = !user.isBlocked && user.isActive;
    final isFavourite = favourites.isFavourite(user.id);
    final favouriteBusy = favourites.isBusy(user.id);
    final canToggleFavourite = isFavourite || canChat;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: isFellowUser
                ? colorScheme.outline
                : AppTheme.primaryContainer,
            child: Text(
              user.name.isNotEmpty ? user.name[0].toUpperCase() : '?',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: isFellowUser
                              ? colorScheme.onSurfaceVariant
                              : colorScheme.onSurface,
                        ),
                      ),
                    ),
                    if (isFavourite)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Icon(
                          Icons.star_rounded,
                          size: 15,
                          color: AppTheme.warning,
                        ),
                      ),
                    if (isFellowUser)
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Deactivated',
                          style: TextStyle(
                            fontSize: 10,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  user.phone,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                if (user.bio != null && user.bio!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    user.bio!,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (canChat) ...[
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () => _openChat(user),
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.secondaryContainer,
                foregroundColor: colorScheme.onSecondaryContainer,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                minimumSize: const Size(0, 34),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.chat_bubble_outline_rounded, size: 15),
                  SizedBox(width: 4),
                  Text('Chat'),
                ],
              ),
            ),
          ],
          const SizedBox(width: 4),
          // A full 48x48 target keeps the overflow button comfortably
          // tappable without stealing width from the name/phone column.
          SizedBox(
            width: 48,
            height: 48,
            child: PopupMenuButton<String>(
              key: const Key('discovery_overflow_menu'),
              tooltip: 'More options',
              padding: EdgeInsets.zero,
              position: PopupMenuPosition.under,
              icon: Icon(
                Icons.more_vert_rounded,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
              onSelected: (value) {
                switch (value) {
                  case 'favourite':
                    _toggleFavourite(user);
                  case 'voice':
                    _startCallFromDiscovery(user, isVideo: false);
                  case 'video':
                    _startCallFromDiscovery(user, isVideo: true);
                  case 'block':
                    ref
                        .read(discoveryNotifierProvider.notifier)
                        .toggleBlock(user);
                }
              },
              itemBuilder: (context) => [
                _menuItem(
                  'favourite',
                  isFavourite ? Icons.star_rounded : Icons.star_border_rounded,
                  isFavourite ? 'Remove from favourites' : 'Add to favourites',
                  enabled: canToggleFavourite && !favouriteBusy,
                  iconColor: isFavourite
                      ? AppTheme.warning
                      : AppTheme.onSurfaceVariant,
                ),
                const PopupMenuDivider(),
                if (!user.isBlocked && user.isActive) ...[
                  _menuItem('voice', Icons.phone_rounded, 'Voice call'),
                  _menuItem('video', Icons.videocam_rounded, 'Video call'),
                ],
                _menuItem(
                  'block',
                  Icons.block,
                  user.isBlocked ? 'Unblock' : 'Block',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String label, {
    bool enabled = true,
    Color? iconColor,
  }) {
    return PopupMenuItem<String>(
      value: value,
      enabled: enabled,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: iconColor ?? AppTheme.onSurfaceVariant),
          SizedBox(width: 12),
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleFavourite(UserSearchResult user) async {
    final isFavourite = ref.read(favouritesProvider).isFavourite(user.id);
    final error = await ref
        .read(favouritesProvider.notifier)
        .setFavourite(user.id, favourite: !isFavourite);
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            error ??
                (isFavourite
                    ? 'Removed from favourites.'
                    : 'Added to favourites.'),
          ),
        ),
      );
  }

  Future<void> _openChat(UserSearchResult user) async {
    final conv = await ref
        .read(conversationListProvider.notifier)
        .createOrOpenConversation(targetUserId: user.id);
    if (conv != null && mounted) {
      context.push('/conversations/${conv.id}');
    }
  }

  Future<void> _startCallFromDiscovery(
    UserSearchResult user, {
    required bool isVideo,
  }) async {
    final conv = await ref
        .read(conversationListProvider.notifier)
        .createOrOpenConversation(targetUserId: user.id);
    if (conv == null || !mounted) return;
    ref
        .read(callProvider.notifier)
        .initiateCall(
          conversationId: conv.id,
          targetUserId: user.id,
          targetUserName: user.name,
          isVideo: isVideo,
        );
    // ignore: use_build_context_synchronously
    context.push('/call/${conv.id}');
  }
}
