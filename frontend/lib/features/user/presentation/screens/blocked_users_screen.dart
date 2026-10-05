import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/models/blocked_user.dart';
import '../providers/user_provider.dart';

class BlockedUsersScreen extends ConsumerStatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  ConsumerState<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends ConsumerState<BlockedUsersScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(blockedUsersNotifierProvider.notifier).loadBlockedUsers();
    });
  }

  void _showUnblockDialog(BlockedUser user) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Unblock Contact'),
        content: Text('Are you sure you want to unblock ${user.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              final success = await ref
                  .read(blockedUsersNotifierProvider.notifier)
                  .unblock(user.blockedUserId);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      success
                          ? 'Unblocked ${user.name}'
                          : 'Failed to unblock user',
                    ),
                  ),
                );
              }
            },
            child: const Text('Unblock'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final blockedState = ref.watch(blockedUsersNotifierProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Blocked Contacts'),
      ),
      body: blockedState.isLoading
          ? const Center(child: CircularProgressIndicator())
          : blockedState.error != null
              ? Center(child: Text('Error: ${blockedState.error}'))
              : blockedState.blockedUsers.isEmpty
                  ? const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.check_circle_outline,
                            size: 56,
                            color: AppTheme.outlineVariant,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'No blocked contacts',
                            style: TextStyle(
                              color: AppTheme.onSurfaceVariant,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: blockedState.blockedUsers.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final user = blockedState.blockedUsers[index];
                        return Card(
                          elevation: 0,
                          color: AppTheme.surfaceContainerLow,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: AppTheme.errorContainer,
                              child: Text(
                                user.name.isNotEmpty
                                    ? user.name[0].toUpperCase()
                                    : '?',
                                style: const TextStyle(
                                  color: AppTheme.error,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            title: Text(
                              user.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              user.phone,
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () => _showUnblockDialog(user),
                              child: const Text(
                                'Unblock',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}
