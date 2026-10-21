import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/config/legal_config.dart';
import '../../../../core/legal/legal_launcher.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/theme_preferences.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/user_provider.dart';

String _themeModeLabel(ThemeMode mode) {
  return switch (mode) {
    ThemeMode.light => 'Light',
    ThemeMode.dark => 'Dark',
    ThemeMode.system => 'System default',
  };
}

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
      shape: RoundedRectangleBorder(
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
                  Text(
                    'Edit Profile',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.onSurface,
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              SizedBox(height: 16),
              TextField(
                controller: nameController,
                decoration: InputDecoration(
                  labelText: 'Display Name',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              SizedBox(height: 16),
              TextField(
                controller: bioController,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Bio / Status',
                  prefixIcon: Icon(Icons.notes),
                ),
              ),
              SizedBox(height: 24),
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

                    if (context.mounted) {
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
                  child: Text('Save Changes'),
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
          if (context.mounted && !success) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Failed to deactivate account')),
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
        title: Text('Profile & Security'),
        actions: [
          IconButton(
            icon: Icon(Icons.edit_outlined),
            tooltip: 'Edit Profile',
            onPressed: profile == null
                ? null
                : () => _showEditProfileDialog(profile.name, profile.bio),
          ),
          IconButton(
            icon: Icon(Icons.search),
            tooltip: 'Find People',
            onPressed: () => context.push('/discovery'),
          ),
        ],
      ),
      body: profileState.isLoading && profile == null
          ? Center(child: CircularProgressIndicator())
          : profileState.error != null && profile == null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Could not load your profile. Please try again.',
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () => ref
                        .read(profileNotifierProvider.notifier)
                        .loadProfile(),
                    child: Text('Retry'),
                  ),
                ],
              ),
            )
          : SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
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
                      padding: EdgeInsets.all(16),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 32,
                            backgroundColor: AppTheme.primary,
                            child: Text(
                              profile?.name.isNotEmpty == true
                                  ? profile!.name[0].toUpperCase()
                                  : 'U',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        profile?.name ?? 'User',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                          color: AppTheme.onSurface,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppTheme.surfaceContainerHigh,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        profile?.isActive == true
                                            ? 'Active'
                                            : 'Inactive',
                                        style: TextStyle(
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
                                  SizedBox(height: 4),
                                  Text(
                                    profile.bio!,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppTheme.onSurfaceVariant,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                                SizedBox(height: 6),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.verified_user,
                                      size: 14,
                                      color: AppTheme.secondary,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'Member',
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
                  SizedBox(height: 20),

                  // Immutable Identity Card
                  Text(
                    'ACCOUNT INFORMATION',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      color: AppTheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    color: AppTheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildIdentityTile(
                            label: 'Phone Number',
                            value: profile?.phone ?? '+1 (555) 000-0000',
                            icon: Icons.phone_iphone,
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 20),

                  // Security & Credentials
                  Text(
                    'SECURITY',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      color: AppTheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    color: AppTheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: AppTheme.surfaceContainerHigh,
                            child: Icon(
                              Icons.password,
                              color: AppTheme.primary,
                              size: 20,
                            ),
                          ),
                          title: Text('Change Password'),
                          subtitle: Text('Update your account password'),
                          trailing: Icon(Icons.chevron_right),
                          onTap: () => context.push('/change-password'),
                        ),
                        Divider(height: 1),
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: AppTheme.surfaceContainerHigh,
                            child: Icon(
                              Icons.block,
                              color: AppTheme.error,
                              size: 20,
                            ),
                          ),
                          title: Text('Blocked Contacts'),
                          subtitle: Text('Manage blocked user relationships'),
                          trailing: Icon(Icons.chevron_right),
                          onTap: () => context.push('/blocked-users'),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 20),

                  // Appearance
                  Text(
                    'APPEARANCE',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      color: AppTheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    color: AppTheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppTheme.surfaceContainerHigh,
                        child: Icon(
                          Icons.palette_outlined,
                          color: AppTheme.primary,
                          size: 20,
                        ),
                      ),
                      title: Text('Themes'),
                      subtitle: Text(
                        _themeModeLabel(ref.watch(themeModeProvider)),
                      ),
                      trailing: Icon(Icons.chevron_right),
                      onTap: () => context.push('/settings/theme'),
                    ),
                  ),
                  SizedBox(height: 20),

                  // Notifications
                  Text(
                    'NOTIFICATIONS',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      color: AppTheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    color: AppTheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppTheme.surfaceContainerHigh,
                        child: Icon(
                          Icons.notifications_outlined,
                          color: AppTheme.secondary,
                          size: 20,
                        ),
                      ),
                      title: Text('Notifications'),
                      subtitle: Text(
                        'Push permission and in-app alert preferences',
                      ),
                      trailing: Icon(Icons.chevron_right),
                      onTap: () => context.push('/settings/notifications'),
                    ),
                  ),
                  SizedBox(height: 20),

                  // Legal
                  Text(
                    'LEGAL',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      color: AppTheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    color: AppTheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: AppTheme.surfaceContainerHigh,
                            child: Icon(
                              Icons.privacy_tip_outlined,
                              color: AppTheme.primary,
                              size: 20,
                            ),
                          ),
                          title: Text('Privacy Policy'),
                          subtitle: Text(
                            'How your personal information is handled',
                          ),
                          trailing: Icon(Icons.open_in_new_rounded, size: 18),
                          onTap: () => LegalLauncher.open(
                            context,
                            LegalConfig.privacyPolicyUrl,
                          ),
                        ),
                        Divider(height: 1),
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: AppTheme.surfaceContainerHigh,
                            child: Icon(
                              Icons.description_outlined,
                              color: AppTheme.secondary,
                              size: 20,
                            ),
                          ),
                          title: Text('Terms & Conditions'),
                          subtitle: Text(
                            'Terms governing your use of PulseChat',
                          ),
                          trailing: Icon(Icons.open_in_new_rounded, size: 18),
                          onTap: () => LegalLauncher.open(
                            context,
                            LegalConfig.termsAndConditionsUrl,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 20),

                  // Destructive Zone & Deactivation
                  Text(
                    'ACCOUNT',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      color: AppTheme.error,
                    ),
                  ),
                  SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    color: AppTheme.errorContainer.withAlpha(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppTheme.errorContainer,
                        child: Icon(
                          Icons.heart_broken,
                          color: AppTheme.error,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        'Account Deactivation',
                        style: TextStyle(
                          color: AppTheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'Halt message ingestion and silence presence',
                      ),
                      trailing: Icon(
                        Icons.warning_amber_rounded,
                        color: AppTheme.error,
                      ),
                      onTap: () =>
                          _showDeactivationDialog(profile?.phone ?? ''),
                    ),
                  ),
                  SizedBox(height: 16),

                  // Log Out Button
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await ref.read(authNotifierProvider.notifier).logout();
                      },
                      icon: Icon(Icons.logout),
                      label: Text('Log Out from Device'),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppTheme.outlineVariant),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 32),
                ],
              ),
            ),
    );
  }

  Widget _buildIdentityTile({
    required String label,
    required String value,
    required IconData icon,
    String? badgeText,
    Color? badgeColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: AppTheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (badgeText != null)
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor ?? AppTheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primaryContainer,
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: 6),
        Row(
          children: [
            Icon(icon, size: 18, color: AppTheme.primary),
            SizedBox(width: 8),
            Text(
              value,
              style: TextStyle(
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
    _timer = Timer.periodic(Duration(seconds: 1), (timer) {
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
      title: Row(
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
          Text(
            'Deactivating your account stops incoming messages and calls. Past messages will remain visible to the people you chatted with.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          SizedBox(height: 12),
          Text(
            'You can reactivate at any time by logging in with your permanent phone: ${widget.phone}',
            style: TextStyle(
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
          child: Text('Cancel'),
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
