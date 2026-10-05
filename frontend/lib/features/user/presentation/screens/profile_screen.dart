import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/user_provider.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(profileNotifierProvider.notifier).loadProfile();
    });
  }

  void _showEditProfileDialog(String currentName, String? currentBio) {
    final nameController = TextEditingController(text: currentName);
    final bioController = TextEditingController(text: currentBio ?? '');

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 24,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Edit Profile',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.onSurface,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Display Name',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: bioController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Bio / Status',
                  prefixIcon: Icon(Icons.notes),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    final newName = nameController.text.trim();
                    final newBio = bioController.text.trim();
                    if (newName.isEmpty) return;

                    Navigator.pop(context);
                    final success = await ref
                        .read(profileNotifierProvider.notifier)
                        .updateProfile(name: newName, bio: newBio);

                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            success
                                ? 'Profile updated successfully'
                                : 'Failed to update profile',
                          ),
                        ),
                      );
                    }
                  },
                  child: const Text('Save Changes'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showDeactivationDialog(String phone) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _DeactivationConfirmDialog(
        phone: phone,
        onConfirm: () async {
          Navigator.pop(context);
          final success = await ref
              .read(profileNotifierProvider.notifier)
              .deactivateAccount();
          if (mounted && !success) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Failed to deactivate account')),
            );
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(profileNotifierProvider);
    final profile = profileState.profile;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile & Security'),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit Profile',
            onPressed: profile == null
                ? null
                : () => _showEditProfileDialog(profile.name, profile.bio),
          ),
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: 'Find People',
            onPressed: () => context.push('/discovery'),
          ),
        ],
      ),
      body: profileState.isLoading && profile == null
          ? const Center(child: CircularProgressIndicator())
          : profileState.error != null && profile == null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Error: ${profileState.error}'),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () => ref
                            .read(profileNotifierProvider.notifier)
                            .loadProfile(),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Profile Card
                      Card(
                        elevation: 0,
                        color: AppTheme.surfaceContainer,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 32,
                                backgroundColor: AppTheme.primary,
                                child: Text(
                                  profile?.name.isNotEmpty == true
                                      ? profile!.name[0].toUpperCase()
                                      : 'U',
                                  style: const TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            profile?.name ?? 'User',
                                            style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.bold,
                                              color: AppTheme.onSurface,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppTheme.surfaceContainerHigh,
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: Text(
                                            profile?.isActive == true
                                                ? 'Active'
                                                : 'Inactive',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: AppTheme.tertiary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (profile?.bio != null &&
                                        profile!.bio!.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        profile.bio!,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: AppTheme.onSurfaceVariant,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                    const SizedBox(height: 6),
                                    const Row(
                                      children: [
                                        Icon(
                                          Icons.verified_user,
                                          size: 14,
                                          color: AppTheme.secondary,
                                        ),
                                        SizedBox(width: 4),
                                        Text(
                                          'Cryptographic Key Holder',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: AppTheme.onSurfaceVariant,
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
                      const SizedBox(height: 20),

                      // Immutable Identity Card
                      const Text(
                        'IMMUTABLE IDENTITY BINDING',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                          color: AppTheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        elevation: 0,
                        color: AppTheme.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildIdentityTile(
                                label: 'Permanent Registered Phone',
                                value: profile?.phone ?? '+1 (555) 000-0000',
                                icon: Icons.phone_iphone,
                                badgeText: 'Permanently Bound',
                                badgeColor: AppTheme.primaryContainer,
                              ),
                              const Divider(height: 24),
                              _buildIdentityTile(
                                label: 'Registered Recovery Email',
                                value: profile?.email ?? 'user@pulsecomm.org',
                                icon: Icons.alternate_email,
                                badgeText: 'Verified OTP',
                                badgeColor: AppTheme.surfaceContainerHigh,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Security & Credentials
                      const Text(
                        'SECURITY & CREDENTIALS',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                          color: AppTheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        elevation: 0,
                        color: AppTheme.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: AppTheme.surfaceContainerHigh,
                                child: Icon(
                                  Icons.password,
                                  color: AppTheme.primary,
                                  size: 20,
                                ),
                              ),
                              title: const Text('Change Password'),
                              subtitle: const Text(
                                'Update active cryptographic passphrase',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => context.push('/change-password'),
                            ),
                            const Divider(height: 1),
                            ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: AppTheme.surfaceContainerHigh,
                                child: Icon(
                                  Icons.lock_reset,
                                  color: AppTheme.secondary,
                                  size: 20,
                                ),
                              ),
                              title: const Text('Passphrase Recovery'),
                              subtitle: const Text(
                                'Test bound email OTP validation flow',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => context.push('/forgot-password'),
                            ),
                            const Divider(height: 1),
                            ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: AppTheme.surfaceContainerHigh,
                                child: Icon(
                                  Icons.block,
                                  color: AppTheme.error,
                                  size: 20,
                                ),
                              ),
                              title: const Text('Blocked Contacts'),
                              subtitle: const Text(
                                'Manage blocked user relationships',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => context.push('/blocked-users'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Connectivity & Node Health
                      const Text(
                        'LOCAL NODE & NETWORK HEALTH',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                          color: AppTheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        elevation: 0,
                        color: AppTheme.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            children: [
                              _buildHealthRow(
                                title: 'Local SQLite Offline Cache',
                                subtitle: 'Synchronized & Encrypted',
                                icon: Icons.storage,
                                status: 'In Sync',
                              ),
                              const Divider(height: 20),
                              _buildHealthRow(
                                title: 'WebSocket Gateway',
                                subtitle: 'PulseChat Monolith V1',
                                icon: Icons.sensors,
                                status: 'Connected',
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Destructive Zone & Deactivation
                      const Text(
                        'ACCOUNT LIFECYCLE',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                          color: AppTheme.error,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        elevation: 0,
                        color: AppTheme.errorContainer.withAlpha(50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: AppTheme.errorContainer,
                            child: Icon(
                              Icons.heart_broken,
                              color: AppTheme.error,
                              size: 20,
                            ),
                          ),
                          title: const Text(
                            'Account Deactivation',
                            style: TextStyle(
                              color: AppTheme.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            'Halt message ingestion and silence presence',
                          ),
                          trailing: const Icon(
                            Icons.warning_amber_rounded,
                            color: AppTheme.error,
                          ),
                          onTap: () => _showDeactivationDialog(
                            profile?.phone ?? '',
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Log Out Button
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await ref
                                .read(authNotifierProvider.notifier)
                                .logout();
                          },
                          icon: const Icon(Icons.logout),
                          label: const Text('Log Out from Device'),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(
                              color: AppTheme.outlineVariant,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
    );
  }

  Widget _buildIdentityTile({
    required String label,
    required String value,
    required IconData icon,
    required String badgeText,
    required Color badgeColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: badgeColor,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                badgeText,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryContainer,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(icon, size: 18, color: AppTheme.primary),
            const SizedBox(width: 8),
            Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.onSurface,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildHealthRow({
    required String title,
    required String subtitle,
    required IconData icon,
    required String status,
  }) {
    return Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: AppTheme.surfaceContainerHigh,
          child: Icon(icon, size: 18, color: AppTheme.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: AppTheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            status,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppTheme.tertiary,
            ),
          ),
        ),
      ],
    );
  }
}

class _DeactivationConfirmDialog extends StatefulWidget {
  final String phone;
  final VoidCallback onConfirm;

  const _DeactivationConfirmDialog({
    required this.phone,
    required this.onConfirm,
  });

  @override
  State<_DeactivationConfirmDialog> createState() =>
      _DeactivationConfirmDialogState();
}

class _DeactivationConfirmDialogState
    extends State<_DeactivationConfirmDialog> {
  int _secondsRemaining = 5;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining > 1) {
        setState(() {
          _secondsRemaining--;
        });
      } else {
        setState(() {
          _secondsRemaining = 0;
        });
        _timer?.cancel();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(
        children: [
          Icon(Icons.warning, color: AppTheme.error),
          SizedBox(width: 8),
          Text(
            'Deactivate Account',
            style: TextStyle(color: AppTheme.error, fontSize: 18),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Deactivating your account stops incoming messages and calls. Historical messages remain preserved according to cryptographic storage guidelines.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 12),
          Text(
            'You can reactivate at any time by logging in with your permanent phone: ${widget.phone}',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.onSurface,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.error,
            foregroundColor: Colors.white,
          ),
          onPressed: _secondsRemaining == 0 ? widget.onConfirm : null,
          child: Text(
            _secondsRemaining > 0
                ? 'Confirm Deactivation (${_secondsRemaining}s)'
                : 'Confirm Deactivation',
          ),
        ),
      ],
    );
  }
}
