import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app_theme.dart';

/// Persistence contract for the user's theme selection.
///
/// The preference is a device-local setting: it is intentionally **not**
/// stored server-side (no new database table, no account sync) because the
/// Master Spec does not define server-side settings synchronization.
abstract interface class ThemePreferenceStore {
  Future<ThemeMode> load();

  Future<void> save(ThemeMode mode);
}

/// Stores the theme selection in the platform secure storage that already
/// holds the session tokens.
class SecureStorageThemePreferenceStore implements ThemePreferenceStore {
  SecureStorageThemePreferenceStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock,
            ),
          );

  static const String storageKey = 'pulsechat_theme_mode';

  final FlutterSecureStorage _storage;

  @override
  Future<ThemeMode> load() async {
    final String? stored;
    try {
      stored = await _storage.read(key: storageKey);
    } catch (_) {
      // A failing storage must never block the app: fall back to the default.
      return ThemeMode.system;
    }
    return switch (stored) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  @override
  Future<void> save(ThemeMode mode) async {
    try {
      await _storage.write(key: storageKey, value: mode.name);
    } catch (_) {
      // Persistence failures must not break the in-app selection.
    }
  }
}

/// In-memory store used by tests and as a safe fallback.
class InMemoryThemePreferenceStore implements ThemePreferenceStore {
  InMemoryThemePreferenceStore([this._mode = ThemeMode.system]);

  ThemeMode _mode;

  @override
  Future<ThemeMode> load() async => _mode;

  @override
  Future<void> save(ThemeMode mode) async => _mode = mode;
}

final themePreferenceStoreProvider = Provider<ThemePreferenceStore>((ref) {
  return SecureStorageThemePreferenceStore();
});

/// Holds the selected theme mode. The initial value is always
/// [ThemeMode.system]; a stored selection is restored right afterwards.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  /// Set once the user made an explicit selection: a later restore must not
  /// overwrite it.
  bool _hasExplicitSelection = false;

  @override
  ThemeMode build() {
    Future.microtask(restore);
    return ThemeMode.system;
  }

  /// Restores the stored selection. Called automatically on start; exposed
  /// so that it can be awaited deterministically.
  Future<void> restore() async {
    final ThemeMode stored = await ref
        .read(themePreferenceStoreProvider)
        .load();
    if (_hasExplicitSelection) return;
    if (stored != state) {
      state = stored;
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == state) return;
    _hasExplicitSelection = true;
    // Persist first: a restore that runs afterwards then reads the same
    // value and cannot revert the selection.
    await ref.read(themePreferenceStoreProvider).save(mode);
    state = mode;
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

/// Resolves the brightness that has to be applied for a selection.
///
/// * [ThemeMode.light] / [ThemeMode.dark] always use the explicit theme,
/// * [ThemeMode.system] follows the platform brightness and therefore
///   follows the operating system when it changes.
///
/// This is a pure function (no theme or font loading), so the mapping can be
/// verified deterministically.
Brightness resolveBrightness(ThemeMode mode, Brightness platformBrightness) {
  return switch (mode) {
    ThemeMode.light => Brightness.light,
    ThemeMode.dark => Brightness.dark,
    ThemeMode.system => platformBrightness,
  };
}

/// Resolves the theme that has to be applied for a selection.
ThemeData resolveThemeData(ThemeMode mode, Brightness platformBrightness) {
  return switch (resolveBrightness(mode, platformBrightness)) {
    Brightness.dark => AppTheme.darkTheme,
    Brightness.light => AppTheme.lightTheme,
  };
}
