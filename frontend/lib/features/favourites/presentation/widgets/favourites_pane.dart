import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../conversation/presentation/providers/conversation_provider.dart';
import '../../domain/models/favourite_contact.dart';
import '../providers/favourites_provider.dart';

/// The persisted favourites list shown as the third Chats segment.
class FavouritesPane extends ConsumerStatefulWidget {
  final String searchQuery;

  const FavouritesPane({super.key, required this.searchQuery});

  @override
  ConsumerState<FavouritesPane> createState() => _FavouritesPaneState();
}

class _FavouritesPaneState extends ConsumerState<FavouritesPane> {
  String? _openingUserId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(favouritesProvider.notifier).loadFavourites();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(favouritesProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final query = widget.searchQuery.trim().toLowerCase();
    final favourites = state.favourites.where((favourite) {
      if (query.isEmpty) return true;
      return favourite.name.toLowerCase().contains(query) ||
          favourite.phone.toLowerCase().contains(query);
    }).toList();

    if (state.isLoading && !state.hasLoaded) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }

    if (state.errorMessage != null &&
        (!state.hasLoaded || state.favourites.isEmpty)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 48,
                color: colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                state.errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colorScheme.error),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                key: const Key('favourites_retry'),
                onPressed: () => ref
                    .read(favouritesProvider.notifier)
                    .loadFavourites(force: true),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (favourites.isEmpty) {
      return _EmptyFavourites(searching: query.isNotEmpty);
    }

    return Column(
      children: [
        if (state.errorMessage != null)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            decoration: BoxDecoration(
              color: colorScheme.errorContainer.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.cloud_off_rounded,
                  size: 18,
                  color: colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    state.errorMessage!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => ref
                      .read(favouritesProvider.notifier)
                      .loadFavourites(force: true),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref
                .read(favouritesProvider.notifier)
                .loadFavourites(force: true),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: favourites.length,
              separatorBuilder: (context, index) => const SizedBox(height: 8),
              itemBuilder: (context, index) =>
                  _buildFavouriteRow(context, favourites[index]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFavouriteRow(BuildContext context, FavouriteContact favourite) {
    final colorScheme = Theme.of(context).colorScheme;
    final opening = _openingUserId == favourite.favouriteUserId;
    final canOpen = favourite.isActive && !favourite.isBlocked;

    return Material(
      color: colorScheme.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: Key('favourite_row_${favourite.favouriteUserId}'),
        borderRadius: BorderRadius.circular(16),
        onTap: opening ? null : () => _openFavourite(favourite),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: favourite.isActive
                    ? colorScheme.primaryContainer
                    : colorScheme.outlineVariant,
                child: Text(
                  favourite.name.isNotEmpty
                      ? favourite.name[0].toUpperCase()
                      : '?',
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
                            favourite.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: favourite.isActive
                                  ? colorScheme.onSurface
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (!favourite.isActive)
                          _StatusBadge(
                            label: 'Deactivated',
                            color: colorScheme.surfaceContainerHigh,
                            textColor: colorScheme.onSurfaceVariant,
                          ),
                        if (favourite.isBlocked)
                          _StatusBadge(
                            label: 'Blocked',
                            color: colorScheme.errorContainer.withValues(
                              alpha: 0.5,
                            ),
                            textColor: colorScheme.onErrorContainer,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      favourite.phone,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (favourite.bio != null && favourite.bio!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        favourite.bio!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (opening)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  canOpen
                      ? Icons.chat_bubble_outline_rounded
                      : favourite.isBlocked
                      ? Icons.block_rounded
                      : Icons.person_off_outlined,
                  size: 20,
                  color: canOpen
                      ? colorScheme.secondary
                      : colorScheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openFavourite(FavouriteContact favourite) async {
    if (_openingUserId != null) return;
    if (favourite.isBlocked) {
      _showSnack(
        'Unblock this contact from their profile before starting a chat.',
      );
      return;
    }
    if (!favourite.isActive) {
      _showSnack('This account has been deactivated.');
      return;
    }

    final cached = ref
        .read(conversationListProvider)
        .conversations
        .where(
          (conversation) =>
              conversation.participant.id == favourite.favouriteUserId,
        )
        .firstOrNull;
    if (cached != null) {
      context.push('/conversations/${cached.id}');
      return;
    }

    setState(() => _openingUserId = favourite.favouriteUserId);
    final conversation = await ref
        .read(conversationListProvider.notifier)
        .createOrOpenConversation(targetUserId: favourite.favouriteUserId);
    if (!mounted) return;
    setState(() => _openingUserId = null);

    if (conversation != null) {
      context.push('/conversations/${conversation.id}');
      return;
    }

    final error = ref.read(conversationListProvider).errorMessage;
    _showSnack(error ?? 'Could not open this chat. Please try again.');
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final Color textColor;

  const _StatusBadge({
    required this.label,
    required this.color,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }
}

class _EmptyFavourites extends StatelessWidget {
  final bool searching;

  const _EmptyFavourites({required this.searching});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHigh,
                shape: BoxShape.circle,
              ),
              child: Icon(
                searching
                    ? Icons.search_off_rounded
                    : Icons.star_border_rounded,
                size: 32,
                color: colorScheme.outline,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              searching ? 'No matching favourites' : 'No favourites yet',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              searching
                  ? 'Try a different name or phone number.'
                  : 'Add people to your favourites from their contact profile '
                        'to find them here quickly.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (!searching) ...[
              const SizedBox(height: 16),
              ElevatedButton.icon(
                key: const Key('favourites_find_people'),
                onPressed: () => context.push('/discovery'),
                icon: const Icon(Icons.person_search_rounded, size: 16),
                label: const Text('Find people'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(160, 40),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
