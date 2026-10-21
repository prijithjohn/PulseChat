import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/routing/app_router.dart';
import 'package:pulsechat/core/theme/theme_preferences.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/domain/models/user_model.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/notifications/application/notification_preferences.dart';
import 'package:pulsechat/features/settings/presentation/screens/notification_settings_screen.dart';
import 'package:pulsechat/features/settings/presentation/screens/theme_selection_screen.dart';

void main() {
  testWidgets('settings routes resolve from the application router', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        authNotifierProvider.overrideWith(_AuthenticatedNotifier.new),
        themePreferenceStoreProvider.overrideWithValue(
          InMemoryThemePreferenceStore(),
        ),
        notificationPreferenceStoreProvider.overrideWithValue(
          InMemoryNotificationPreferenceStore(),
        ),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(routerProvider);
    // Navigating before the first frame guarantees that the router starts at
    // the settings route instead of restoring the session first.
    router.go('/settings/theme');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: ThemeData(useMaterial3: true),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Regression guard for "GoException: no routes for location:
    // /settings/theme".
    expect(find.byType(ThemeSelectionScreen), findsOneWidget);
    expect(find.text('Themes'), findsOneWidget);
    expect(find.byKey(const Key('theme-option-light')), findsOneWidget);
    expect(find.byKey(const Key('theme-option-dark')), findsOneWidget);
    expect(find.byKey(const Key('theme-option-system')), findsOneWidget);

    router.go('/settings/notifications');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(NotificationSettingsScreen), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(
      find.byKey(const Key('notification-in-app-alerts-switch')),
      findsOneWidget,
    );
  });
}

class _AuthenticatedNotifier extends AuthNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    UserModel(
      id: 'me-1',
      name: 'User One',
      email: 'user@example.com',
      phone: '+15550001111',
      isVerified: true,
      isActive: true,
      createdAt: DateTime.utc(2026),
    ),
  );
}
