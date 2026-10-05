import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../conversation/presentation/providers/conversation_provider.dart';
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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    if (value.trim().isNotEmpty) {
      ref.read(discoveryNotifierProvider.notifier).search(value.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final discoveryState = ref.watch(discoveryNotifierProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Discover People')),
      body: Column(
        children: [
          // Search Mode Toggle Tabs
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: AppTheme.surfaceContainerLow,
            child: Row(
              children: [
                Expanded(
                  child: SegmentedButton<SearchMode>(
                    segments: const [
                      ButtonSegment(
                        value: SearchMode.phone,
                        label: Text('By Phone'),
                        icon: Icon(Icons.phone),
                      ),
                      ButtonSegment(
                        value: SearchMode.name,
                        label: Text('By Name'),
                        icon: Icon(Icons.person),
                      ),
                    ],
                    selected: {discoveryState.mode},
                    onSelectionChanged: (Set<SearchMode> newSelection) {
                      ref
                          .read(discoveryNotifierProvider.notifier)
                          .setMode(newSelection.first);
                    },
                  ),
                ),
              ],
            ),
          ),

          // Search Field
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _searchController,
              keyboardType: discoveryState.mode == SearchMode.phone
                  ? TextInputType.phone
                  : TextInputType.text,
              decoration: InputDecoration(
                hintText: discoveryState.mode == SearchMode.phone
                    ? 'Enter phone number (e.g. +15551234567)'
                    : 'Enter contact name...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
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
                ? const Center(child: CircularProgressIndicator())
                : discoveryState.error != null
                ? Center(
                    child: Text(
                      'Error: ${discoveryState.error}',
                      style: const TextStyle(color: AppTheme.error),
                    ),
                  )
                : discoveryState.query.isEmpty
                ? const Center(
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
                          'Search for people by phone or name',
                          style: TextStyle(
                            color: AppTheme.onSurfaceVariant,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  )
                : discoveryState.results.isEmpty
                ? const Center(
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    itemCount: discoveryState.results.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final user = discoveryState.results[index];
                      return _buildUserCard(user);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildUserCard(UserSearchResult user) {
    final isFellowUser = !user.isActive;

    return Card(
      elevation: 0,
      color: AppTheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: isFellowUser ? AppTheme.outline : AppTheme.primary,
          child: Text(
            user.name.isNotEmpty ? user.name[0].toUpperCase() : '?',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                user.name,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isFellowUser
                      ? AppTheme.onSurfaceVariant
                      : AppTheme.onSurface,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isFellowUser)
              Container(
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Deactivated',
                  style: TextStyle(
                    fontSize: 10,
                    color: AppTheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            Text(user.phone, style: const TextStyle(fontSize: 12)),
            if (user.bio != null && user.bio!.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                user.bio!,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!user.isBlocked && user.isActive)
              IconButton(
                icon: const Icon(Icons.chat_bubble_outline, size: 20),
                color: AppTheme.secondary,
                tooltip: 'Start Conversation',
                onPressed: () async {
                  final conv = await ref
                      .read(conversationListProvider.notifier)
                      .createOrOpenConversation(targetUserId: user.id);
                  if (context.mounted && conv != null) {
                    context.push('/conversations/${conv.id}');
                  }
                },
              ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: user.isBlocked
                    ? AppTheme.surfaceContainerHighest
                    : AppTheme.errorContainer,
                foregroundColor: user.isBlocked
                    ? AppTheme.onSurface
                    : AppTheme.error,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () {
                ref.read(discoveryNotifierProvider.notifier).toggleBlock(user);
              },
              child: Text(
                user.isBlocked ? 'Unblock' : 'Block',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
