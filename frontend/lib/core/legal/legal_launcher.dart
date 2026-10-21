import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens the PulseChat legal documents in the device's external browser.
///
/// Launch failures are reported through a [SnackBar] so the app never crashes
/// when a URL cannot be opened. A lightweight guard prevents duplicate
/// launches from rapid repeated taps.
class LegalLauncher {
  LegalLauncher._();

  /// Override in tests to avoid touching the platform URL launcher.
  static Future<bool> Function(Uri uri, LaunchMode mode)? launcherOverride;

  static bool _busy = false;

  /// Resets the duplicate-tap guard. Exposed for tests only.
  @visibleForTesting
  static void resetBusy() => _busy = false;

  static Future<void> open(BuildContext context, String url) async {
    if (_busy) return;
    _busy = true;
    try {
      final uri = Uri.parse(url);
      final launch = launcherOverride ?? _defaultLaunch;
      final ok = await launch(uri, LaunchMode.externalApplication);
      if (!ok && context.mounted) {
        _showError(context);
      }
    } catch (_) {
      if (context.mounted) {
        _showError(context);
      }
    } finally {
      _busy = false;
    }
  }

  static Future<bool> _defaultLaunch(Uri uri, LaunchMode mode) =>
      launchUrl(uri, mode: mode);

  static void _showError(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Could not open the page. Please try again.'),
      ),
    );
  }
}
