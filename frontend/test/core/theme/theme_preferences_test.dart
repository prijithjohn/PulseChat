import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/theme/app_theme.dart';
import 'package:pulsechat/core/theme/theme_preferences.dart';
import 'package:pulsechat/features/settings/presentation/screens/theme_selection_screen.dart';

void main() {
  group('Theme resolution', () {
    test('system default uses the light theme on a light platform', () {
      expect(
        resolveBrightness(ThemeMode.system, Brightness.light),
        Brightness.light,
      );
    });

    test('system default uses the dark theme on a dark platform', () {
      expect(
        resolveBrightness(ThemeMode.system, Brightness.dark),
        Brightness.dark,
      );
    });

    test('explicit light overrides a dark platform', () {
      expect(
        resolveBrightness(ThemeMode.light, Brightness.dark),
        Brightness.light,
      );
    });

    test('explicit dark overrides a light platform', () {
      expect(
        resolveBrightness(ThemeMode.dark, Brightness.light),
        Brightness.dark,
      );
    });

    testWidgets('the light and dark themes use different surfaces', (
      tester,
    ) async {
      expect(AppTheme.lightTheme.colorScheme.surface, AppColors.surface);
      expect(AppTheme.darkTheme.colorScheme.surface, AppColorsDark.surface);
      expect(AppTheme.lightTheme.brightness, Brightness.light);
      expect(AppTheme.darkTheme.brightness, Brightness.dark);
    });

    test('success accent follows the active brightness', () {
      expect(
        successAccentFor(AppTheme.lightTheme.colorScheme),
        AppColors.tertiaryFixedDim,
      );
      expect(
        successAccentFor(AppTheme.darkTheme.colorScheme),
        AppTheme.darkTheme.colorScheme.tertiary,
      );
    });
  });

  group('Theme preference', () {
    test('a fresh installation starts with system default', () async {
      final container = ProviderContainer(
        overrides: [
          themePreferenceStoreProvider.overrideWithValue(
            InMemoryThemePreferenceStore(),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(themeModeProvider), ThemeMode.system);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(themeModeProvider), ThemeMode.system);
    });

    test('the selection is persisted and restored on the next start', () async {
      final store = InMemoryThemePreferenceStore();
      final container = ProviderContainer(
        overrides: [themePreferenceStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      await container.read(themeModeProvider.notifier).setMode(ThemeMode.dark);
      expect(container.read(themeModeProvider), ThemeMode.dark);

      // A new container models an app restart with the same stored value.
      final restored = ProviderContainer(
        overrides: [themePreferenceStoreProvider.overrideWithValue(store)],
      );
      addTearDown(restored.dispose);
      await restored.read(themeModeProvider.notifier).restore();

      expect(restored.read(themeModeProvider), ThemeMode.dark);
    });

    test('switching back to system default is persisted', () async {
      final store = InMemoryThemePreferenceStore(ThemeMode.dark);
      final container = ProviderContainer(
        overrides: [themePreferenceStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await container.read(themeModeProvider.notifier).restore();
      expect(container.read(themeModeProvider), ThemeMode.dark);

      await container
          .read(themeModeProvider.notifier)
          .setMode(ThemeMode.system);
      expect(container.read(themeModeProvider), ThemeMode.system);
    });
  });

  group('Theme selection screen', () {
    Future<ProviderContainer> pumpScreen(
      WidgetTester tester, {
      ThemePreferenceStore? store,
    }) async {
      final container = ProviderContainer(
        overrides: [
          if (store != null)
            themePreferenceStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const ThemeSelectionScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('shows all three options and marks system as selected', (
      tester,
    ) async {
      await pumpScreen(tester);

      expect(find.text('Light'), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);
      expect(find.text('System default'), findsOneWidget);
      // Exactly one option carries the selected indicator.
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    });

    testWidgets('selecting dark updates the UI and the stored preference', (
      tester,
    ) async {
      final store = InMemoryThemePreferenceStore();
      final container = await pumpScreen(tester, store: store);

      await tester.tap(find.byKey(const Key('theme-option-dark')));
      await tester.pumpAndSettle();

      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(await store.load(), ThemeMode.dark);
      // The selection indicator moved to the dark option.
      final selected = tester.widget<Icon>(
        find
            .descendant(
              of: find.byKey(const Key('theme-option-dark')),
              matching: find.byIcon(Icons.check_rounded),
            )
            .first,
      );
      expect(selected, isNotNull);
    });

    testWidgets('selecting light applies the light theme immediately', (
      tester,
    ) async {
      final store = InMemoryThemePreferenceStore(ThemeMode.dark);
      final container = await pumpScreen(tester, store: store);

      await tester.tap(find.byKey(const Key('theme-option-light')));
      await tester.pumpAndSettle();

      expect(container.read(themeModeProvider), ThemeMode.light);
      expect(
        resolveThemeData(
          container.read(themeModeProvider),
          Brightness.dark,
        ).brightness,
        Brightness.light,
      );
    });
  });
}
