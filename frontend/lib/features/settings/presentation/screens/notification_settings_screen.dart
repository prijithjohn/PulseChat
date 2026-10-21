import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../notifications/application/notification_preferences.dart';

/// Notification settings screen.
///
/// It separates the two independent controls:
///  * the operating-system notification permission (managed by the OS), and
///  * the in-app alert preference of this device (managed by PulseChat).
class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends ConsumerState<NotificationSettingsScreen> {
  PermissionStatus _permissionStatus = PermissionStatus.denied;
  bool _permissionSupported = true;

  @override
  void initState() {
    super.initState();
    _loadPermissionStatus();
  }

  Future<void> _loadPermissionStatus() async {
    PermissionStatus status;
    bool supported = true;
    try {
      status = await Permission.notification.status;
    } catch (_) {
      // Not supported on this platform (e.g. web): show the state as
      // "unavailable" instead of failing the screen.
      status = PermissionStatus.denied;
      supported = false;
    }
    if (!mounted) return;
    setState(() {
      _permissionStatus = status;
      _permissionSupported = supported;
    });
  }

  String _permissionLabel() {
    if (!_permissionSupported) return 'Not available on this platform';
    return switch (_permissionStatus) {
      PermissionStatus.granted => 'Allowed',
      PermissionStatus.provisional => 'Provisional (quiet delivery)',
      PermissionStatus.denied => 'Blocked',
      PermissionStatus.limited => 'Limited',
      PermissionStatus.restricted => 'Restricted',
      PermissionStatus.permanentlyDenied => 'Blocked',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final preferences = ref.watch(notificationPreferencesProvider);
    final granted =
        _permissionSupported &&
        (_permissionStatus == PermissionStatus.granted ||
            _permissionStatus == PermissionStatus.provisional);

    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        children: [
          Text(
            'SYSTEM PERMISSION',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: colorScheme.surfaceContainerHigh,
                    child: Icon(
                      Icons.notifications_active_outlined,
                      size: 20,
                      color: granted ? colorScheme.tertiary : colorScheme.error,
                    ),
                  ),
                  title: const Text('Push notifications'),
                  subtitle: Text(
                    _permissionSupported
                        ? 'System permission: ${_permissionLabel()}'
                        : _permissionLabel(),
                  ),
                  trailing: granted
                      ? const Icon(Icons.check_circle, color: Color(0xFF006B4C))
                      : null,
                ),
                if (!_permissionSupported || !granted) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: colorScheme.surfaceContainerHigh,
                      child: Icon(
                        Icons.open_in_new,
                        size: 20,
                        color: colorScheme.primary,
                      ),
                    ),
                    title: const Text('Open system settings'),
                    subtitle: const Text(
                      'Notification permission is managed by your device',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      try {
                        await openAppSettings();
                      } catch (_) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Could not open the system settings for this app.',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'IN-APP ALERTS',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: SwitchListTile(
              key: const Key('notification-in-app-alerts-switch'),
              value: preferences.showInAppAlerts,
              onChanged: (value) => ref
                  .read(notificationPreferencesProvider.notifier)
                  .setShowInAppAlerts(value),
              title: const Text('Show in-app alerts'),
              subtitle: const Text(
                'Show an alert inside PulseChat when a message arrives while '
                'the app is open. Background push notifications are delivered '
                'by the system and follow the permission above.',
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Turning off in-app alerts only affects this device. It does not '
            'revoke the system notification permission.',
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
