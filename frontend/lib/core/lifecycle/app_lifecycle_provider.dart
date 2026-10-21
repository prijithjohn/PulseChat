import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Coarse app lifecycle phase, exposed app-wide.
///
/// Consumers that must react to the app leaving or entering the foreground
/// (e.g. closing the WebSocket when the app is backgrounded so presence
/// reflects the visible app, and reconnecting on resume) watch this provider
/// instead of each registering their own WidgetsBindingObserver.
enum AppLifecyclePhase { resumed, inactive, paused, hidden, detached }

AppLifecyclePhase _lifecyclePhase(AppLifecycleState state) {
  switch (state) {
    case AppLifecycleState.resumed:
      return AppLifecyclePhase.resumed;
    case AppLifecycleState.inactive:
      return AppLifecyclePhase.inactive;
    case AppLifecycleState.paused:
      return AppLifecyclePhase.paused;
    case AppLifecycleState.hidden:
      return AppLifecyclePhase.hidden;
    case AppLifecycleState.detached:
      return AppLifecyclePhase.detached;
  }
}

/// Watches [WidgetsBinding] lifecycle changes and publishes them app-wide.
class AppLifecycleNotifier extends Notifier<AppLifecyclePhase> {
  @override
  AppLifecyclePhase build() {
    final observer = _AppLifecycleObserver(this);
    WidgetsBinding.instance.addObserver(observer);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
    final current = WidgetsBinding.instance.lifecycleState;
    return current == null
        ? AppLifecyclePhase.resumed
        : _lifecyclePhase(current);
  }

  /// Publishes a lifecycle phase change (ignores no-op updates).
  void update(AppLifecyclePhase phase) {
    if (state == phase) return;
    state = phase;
  }
}

class _AppLifecycleObserver extends WidgetsBindingObserver {
  _AppLifecycleObserver(this._notifier);

  final AppLifecycleNotifier _notifier;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _notifier.update(_lifecyclePhase(state));
}

final appLifecycleProvider =
    NotifierProvider<AppLifecycleNotifier, AppLifecyclePhase>(
      AppLifecycleNotifier.new,
    );
