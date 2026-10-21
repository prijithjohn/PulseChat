import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/favourites/presentation/providers/favourites_provider.dart';
import 'package:pulsechat/features/user/domain/models/user_search_result.dart';
import 'package:pulsechat/features/user/presentation/providers/user_provider.dart';
import 'package:pulsechat/features/user/presentation/screens/user_discovery_screen.dart';

import '../support/fake_favourite_repository.dart';

void main() {
  testWidgets('New Chat cards fit a narrow screen with a 48px menu target', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0051D5),
      brightness: Brightness.light,
    );
    final container = ProviderContainer(
      overrides: [
        discoveryNotifierProvider.overrideWith(_FakeDiscoveryNotifier.new),
        favouriteRepositoryProvider.overrideWithValue(
          FakeFavouriteRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true, colorScheme: colorScheme),
          home: const UserDiscoveryScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Alice Johnson'), findsOneWidget);
    expect(find.text('Deactivated'), findsOneWidget);
    // The deactivated account must not offer a new chat.
    expect(find.byType(FilledButton), findsOneWidget);

    final chatButton = tester.widget<FilledButton>(
      find.byType(FilledButton).first,
    );
    expect(
      chatButton.style?.backgroundColor?.resolve(<WidgetState>{}),
      colorScheme.secondaryContainer,
    );
    expect(
      chatButton.style?.foregroundColor?.resolve(<WidgetState>{}),
      colorScheme.onSecondaryContainer,
    );

    final overflow = find.byKey(const Key('discovery_overflow_menu')).first;
    expect(tester.getSize(overflow), const Size(48, 48));
    expect(
      tester.widget<PopupMenuButton<String>>(overflow).tooltip,
      'More options',
    );
  });

  testWidgets('New Chat cards render in dark mode without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        discoveryNotifierProvider.overrideWith(_FakeDiscoveryNotifier.new),
        favouriteRepositoryProvider.overrideWithValue(
          FakeFavouriteRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF0051D5),
              brightness: Brightness.dark,
            ),
          ),
          home: const UserDiscoveryScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Alice Johnson'), findsOneWidget);
  });

  testWidgets('New Chat overflow adds and removes a favourite', (tester) async {
    final favouriteRepository = FakeFavouriteRepository();
    final container = ProviderContainer(
      overrides: [
        discoveryNotifierProvider.overrideWith(_FakeDiscoveryNotifier.new),
        favouriteRepositoryProvider.overrideWithValue(favouriteRepository),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF0051D5),
            ),
          ),
          home: const UserDiscoveryScreen(),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('discovery_overflow_menu')).first);
    await tester.pumpAndSettle();
    expect(find.text('Add to favourites'), findsOneWidget);

    await tester.tap(find.text('Add to favourites'));
    await tester.pumpAndSettle();
    expect(favouriteRepository.addCalls, ['user-1']);
    expect(find.text('Added to favourites.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('discovery_overflow_menu')).first);
    await tester.pumpAndSettle();
    expect(find.text('Remove from favourites'), findsOneWidget);

    await tester.tap(find.text('Remove from favourites'));
    await tester.pumpAndSettle();
    expect(favouriteRepository.removeCalls, ['user-1']);

    await tester.tap(find.byKey(const Key('discovery_overflow_menu')).first);
    await tester.pumpAndSettle();
    expect(find.text('Add to favourites'), findsOneWidget);
  });
}

class _FakeDiscoveryNotifier extends DiscoveryNotifier {
  @override
  DiscoveryState build() {
    return const DiscoveryState(
      query: 'a',
      results: [
        UserSearchResult(
          id: 'user-1',
          name: 'Alice Johnson',
          phone: '+15550001111',
          bio: 'Available for a chat',
          isActive: true,
        ),
        UserSearchResult(
          id: 'user-2',
          name: 'Deactivated Person With A Very Long Display Name',
          phone: '+15550002222',
          isActive: false,
        ),
      ],
    );
  }
}
