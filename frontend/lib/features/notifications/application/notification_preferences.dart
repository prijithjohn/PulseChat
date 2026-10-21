import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Device-local notification preferences.
///
/// The Master Spec defines FCM push delivery but **no server-side
/// preference storage**, and the database consolidation deliberately keeps the
/// schema at eight tables (no settings table). The preferences below are
/// therefore device-local: they are honoured by this client only.
///
/// * [showInAppAlerts] controls the in-app alert that is shown when a
///   message arrives while the app is in the foreground. It does not (and
///   cannot) suppress a background push that the operating system delivers —
///   that is governed by the OS notification permission.
class NotificationPreferences {
  const NotificationPreferences({this.showInAppAlerts = true});

  final bool showInAppAlerts;

  NotificationPreferences copyWith({bool? showInAppAlerts}) {
    return NotificationPreferences(
      showInAppAlerts: showInAppAlerts ?? this.showInAppAlerts,
    );
  }
}

/// Persistence contract for the device-local notification preferences.
abstract interface class NotificationPreferenceStore {
  Future<NotificationPreferences> load();

  Future<void> save(NotificationPreferences preferences);
}

class SecureStorageNotificationPreferenceStore
    implements NotificationPreferenceStore {
  SecureStorageNotificationPreferenceStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock,
            ),
          );

  static const String storageKey = 'pulsechat_in_app_alerts';

  final FlutterSecureStorage _storage;

  @override
  Future<NotificationPreferences> load() async {
    try {
      final String? stored = await _storage.read(key: storageKey);
      if (stored == null) return const NotificationPreferences();
      return NotificationPreferences(showInAppAlerts: stored == 'true');
    } catch (_) {
      return const NotificationPreferences();
    }
  }

  @override
  Future<void> save(NotificationPreferences preferences) async {
    try {
      await _storage.write(
        key: storageKey,
        value: preferences.showInAppAlerts ? 'true' : 'false',
      );
    } catch (_) {
      // Persistence failures must not break the in-app selection.
    }
  }
}

class InMemoryNotificationPreferenceStore
    implements NotificationPreferenceStore {
  InMemoryNotificationPreferenceStore([
    this._preferences = const NotificationPreferences(),
  ]);

  NotificationPreferences _preferences;

  @override
  Future<NotificationPreferences> load() async => _preferences;

  @override
  Future<void> save(NotificationPreferences preferences) async =>
      _preferences = preferences;
}

final notificationPreferenceStoreProvider =
    Provider<NotificationPreferenceStore>((ref) {
      return SecureStorageNotificationPreferenceStore();
    });

class NotificationPreferencesNotifier
    extends Notifier<NotificationPreferences> {
  /// Set once the user changed the preference explicitly: a later restore
  /// must not overwrite it.
  bool _hasExplicitSelection = false;

  @override
  NotificationPreferences build() {
    Future.microtask(restore);
    return const NotificationPreferences();
  }

  /// Restores the stored preferences. Called automatically on start; exposed
  /// so that it can be awaited deterministically.
  Future<void> restore() async {
    final NotificationPreferences stored = await ref
        .read(notificationPreferenceStoreProvider)
        .load();
    if (_hasExplicitSelection) return;
    if (stored.showInAppAlerts != state.showInAppAlerts) {
      state = stored;
    }
  }

  Future<void> setShowInAppAlerts(bool value) async {
    if (value == state.showInAppAlerts) return;
    _hasExplicitSelection = true;
    // Persist first: a restore that runs afterwards then reads the same
    // value and cannot revert the selection.
    await ref
        .read(notificationPreferenceStoreProvider)
        .save(state.copyWith(showInAppAlerts: value));
    state = state.copyWith(showInAppAlerts: value);
  }
}

final notificationPreferencesProvider =
    NotifierProvider<NotificationPreferencesNotifier, NotificationPreferences>(
      NotificationPreferencesNotifier.new,
    );
