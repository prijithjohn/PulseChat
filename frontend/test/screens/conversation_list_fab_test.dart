import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pulsechat/core/theme/app_theme.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/domain/models/user_model.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/conversation/data/conversation_repository.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_summary.dart';
import 'package:pulsechat/features/conversation/presentation/providers/conversation_provider.dart';
import 'package:pulsechat/features/conversation/presentation/screens/conversation_list_screen.dart';

/// The New Chat FAB is the only colour choice this screen makes itself; it must
/// stay legible on the dark inbox surfaces without being a bright block.
void main() {
  Future<ThemeData> pumpInbox(
    WidgetTester tester, {
    required Brightness brightness,
  }) async {
    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF0051D5),
        brightness: brightness,
      ),
    );
    // The screen's other colours come from the shared AppTheme tokens; binding
    // the same theme keeps them consistent with the MaterialApp under test.
    AppTheme.bindTheme(theme);

    final container = ProviderContainer(
      overrides: [
        authNotifierProvider.overrideWith(_AuthenticatedNotifier.new),
        conversationRepositoryProvider.overrideWith(
          (ref) => _EmptyConversationRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const ConversationListScreen(),
        ),
        GoRoute(
          path: '/discovery',
          builder: (context, state) =>
              const Scaffold(body: Text('New chat discovery')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(theme: theme, routerConfig: router),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(seconds: 1));
    return theme;
  }

  testWidgets('light mode keeps the existing brand fill and white label', (
    tester,
  ) async {
    final theme = await pumpInbox(tester, brightness: Brightness.light);

    final fab = tester.widget<FloatingActionButton>(
      find.byType(FloatingActionButton),
    );
    expect(fab.backgroundColor, theme.colorScheme.secondary);
    expect(fab.foregroundColor, theme.colorScheme.onSecondary);
    expect(fab.foregroundColor, isNot(Colors.black));
  });

  testWidgets('dark mode uses a dark container with a readable label', (
    tester,
  ) async {
    final theme = await pumpInbox(tester, brightness: Brightness.dark);
    final scheme = theme.colorScheme;

    final fab = tester.widget<FloatingActionButton>(
      find.byType(FloatingActionButton),
    );
    expect(fab.backgroundColor, scheme.secondaryContainer);
    expect(fab.foregroundColor, scheme.onSecondaryContainer);
    // The previous implementation used white on the bright light-blue
    // `secondary` fill, which was the reported glare/low-contrast problem.
    expect(fab.backgroundColor, isNot(scheme.secondary));
    expect(fab.foregroundColor, isNot(Colors.white));

    final contrast = _contrastRatio(fab.foregroundColor!, fab.backgroundColor!);
    expect(contrast, greaterThanOrEqualTo(4.5));
  });

  testWidgets('New Chat still opens the chat creation flow', (tester) async {
    await pumpInbox(tester, brightness: Brightness.dark);

    await tester.tap(find.text('New Chat'));
    await tester.pumpAndSettle();

    expect(find.text('New chat discovery'), findsOneWidget);
  });
}

double _contrastRatio(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  final lighter = math.max(a, b);
  final darker = math.min(a, b);
  return (lighter + 0.05) / (darker + 0.05);
}

class _EmptyConversationRepository extends ConversationRepository {
  _EmptyConversationRepository() : super(dio: Dio());

  @override
  Future<List<ConversationSummary>> listConversations() async => const [];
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
