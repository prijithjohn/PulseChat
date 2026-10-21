import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/theme/theme_preferences.dart';
import 'package:pulsechat/features/settings/presentation/screens/theme_selection_screen.dart';

ThemeData _theme(Brightness brightness) => ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF0051D5),
    brightness: brightness,
  ),
);

void main() {
  testWidgets(
    'theme cards show one selected indicator and persist the choice',
    (tester) async {
      final store = InMemoryThemePreferenceStore(ThemeMode.light);
      final container = ProviderContainer(
        overrides: [themePreferenceStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await container.read(themeModeProvider.notifier).restore();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: _theme(Brightness.light),
            home: const ThemeSelectionScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('theme-option-light')), findsOneWidget);
      expect(find.byKey(const Key('theme-option-dark')), findsOneWidget);
      expect(find.byKey(const Key('theme-option-system')), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('theme-option-light')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('theme-option-dark')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(await store.load(), ThemeMode.dark);
      expect(
        find.descendant(
          of: find.byKey(const Key('theme-option-dark')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('theme-option-light')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsNothing,
      );
    },
  );

  testWidgets('theme cards render in dark mode without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = InMemoryThemePreferenceStore(ThemeMode.dark);
    final container = ProviderContainer(
      overrides: [themePreferenceStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    await container.read(themeModeProvider.notifier).restore();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: _theme(Brightness.dark),
          home: const ThemeSelectionScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Themes'), findsOneWidget);
    expect(find.byType(ListView), findsOneWidget);
  });
}
