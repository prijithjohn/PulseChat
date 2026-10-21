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
import 'package:pulsechat/features/conversation/domain/models/conversation_participant_summary.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_summary.dart';
import 'package:pulsechat/features/conversation/presentation/providers/conversation_provider.dart';
import 'package:pulsechat/features/conversation/presentation/screens/conversation_list_screen.dart';
import 'package:pulsechat/features/favourites/domain/models/favourite_contact.dart';
import 'package:pulsechat/features/favourites/presentation/providers/favourites_provider.dart';

import '../support/fake_favourite_repository.dart';

void main() {
  testWidgets('Chats keeps All, Unread, Favourites order at 320px', (
    tester,
  ) async {
    await _pumpChats(
      tester,
      size: const Size(320, 640),
      brightness: Brightness.dark,
    );

    final allTab = find.byKey(const Key('chats_tab_all'));
    final unreadTab = find.byKey(const Key('chats_tab_unread'));
    final favouritesTab = find.byKey(const Key('chats_tab_favourites'));
    expect(allTab, findsOneWidget);
    expect(unreadTab, findsOneWidget);
    expect(favouritesTab, findsOneWidget);
    expect(
      tester.getCenter(allTab).dx,
      lessThan(tester.getCenter(unreadTab).dx),
    );
    expect(
      tester.getCenter(unreadTab).dx,
      lessThan(tester.getCenter(favouritesTab).dx),
    );

    await tester.tap(favouritesTab);
    await tester.pumpAndSettle();

    expect(find.text('No favourites yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty favourites offers the New Chat discovery flow', (
    tester,
  ) async {
    await _pumpChats(tester);

    await tester.tap(find.byKey(const Key('chats_tab_favourites')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Add people to your favourites from their contact profile '
        'to find them here quickly.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('favourites_find_people')));
    await tester.pumpAndSettle();
    expect(find.text('New chat discovery'), findsOneWidget);
  });

  testWidgets('favourites search narrows rows and shows contact states', (
    tester,
  ) async {
    final harness = await _pumpChats(
      tester,
      favourites: [
        buildFavourite(userId: 'user-1', name: 'Alice Active'),
        buildFavourite(userId: 'user-2', name: 'Bob Blocked', isBlocked: true),
        buildFavourite(
          userId: 'user-3',
          name: 'Charlie Deactivated',
          isActive: false,
        ),
      ],
    );

    await tester.tap(find.byKey(const Key('chats_tab_favourites')));
    await tester.pumpAndSettle();

    expect(find.text('Alice Active'), findsOneWidget);
    expect(find.text('Bob Blocked'), findsOneWidget);
    expect(find.text('Charlie Deactivated'), findsOneWidget);
    expect(find.text('Blocked'), findsOneWidget);
    expect(find.text('Deactivated'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'bob');
    await tester.pump();

    expect(find.text('Alice Active'), findsNothing);
    expect(find.text('Charlie Deactivated'), findsNothing);
    expect(find.text('Bob Blocked'), findsOneWidget);

    await tester.tap(find.byKey(const Key('favourite_row_user-2')));
    await tester.pump();
    expect(
      find.text(
        'Unblock this contact from their profile before starting a chat.',
      ),
      findsOneWidget,
    );
    expect(harness.conversationRepository.createTargets, isEmpty);
  });

  testWidgets('an existing conversation opens without creating another', (
    tester,
  ) async {
    final harness = await _pumpChats(
      tester,
      favourites: [buildFavourite(userId: 'user-1', name: 'Alice')],
      conversations: [
        _summary(id: 'conversation-1', userId: 'user-1', name: 'Alice'),
      ],
    );

    await tester.tap(find.byKey(const Key('chats_tab_favourites')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('favourite_row_user-1')));
    await tester.pumpAndSettle();

    expect(find.text('Chat Screen'), findsOneWidget);
    expect(harness.conversationRepository.createTargets, isEmpty);
  });

  testWidgets('a favourite without a conversation creates one on tap', (
    tester,
  ) async {
    final harness = await _pumpChats(
      tester,
      favourites: [buildFavourite(userId: 'user-1', name: 'Alice')],
      createdConversation: _summary(
        id: 'conversation-9',
        userId: 'user-1',
        name: 'Alice',
      ),
    );

    await tester.tap(find.byKey(const Key('chats_tab_favourites')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('favourite_row_user-1')));
    await tester.pumpAndSettle();

    expect(harness.conversationRepository.createTargets, ['user-1']);
    expect(find.text('Chat Screen'), findsOneWidget);
  });

  testWidgets('adding and removing a favourite updates the tab immediately', (
    tester,
  ) async {
    final harness = await _pumpChats(tester);
    harness.favouriteRepository.buildContact = (userId) =>
        buildFavourite(userId: userId, name: 'Alice');

    await tester.tap(find.byKey(const Key('chats_tab_favourites')));
    await tester.pumpAndSettle();
    expect(find.text('No favourites yet'), findsOneWidget);

    await harness.container
        .read(favouritesProvider.notifier)
        .addFavourite('user-1');
    await tester.pump();
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('No favourites yet'), findsNothing);

    await harness.container
        .read(favouritesProvider.notifier)
        .removeFavourite('user-1');
    await tester.pump();
    expect(find.text('No favourites yet'), findsOneWidget);
  });

  testWidgets('favourite load failures can be retried', (tester) async {
    final harness = await _pumpChats(tester);
    harness.favouriteRepository.listError = 'Favourites are unavailable.';

    await tester.tap(find.byKey(const Key('chats_tab_favourites')));
    await tester.pumpAndSettle();
    expect(find.text('Favourites are unavailable.'), findsOneWidget);

    harness.favouriteRepository.listError = null;
    await tester.tap(find.byKey(const Key('favourites_retry')));
    await tester.pumpAndSettle();
    expect(find.text('No favourites yet'), findsOneWidget);
  });

  testWidgets('deleting a conversation clears it from Favourites', (
    tester,
  ) async {
    final harness = await _pumpChats(
      tester,
      favourites: [buildFavourite(userId: 'user-1', name: 'Alice')],
      conversations: [
        _summary(id: 'conversation-1', userId: 'user-1', name: 'Alice'),
      ],
    );

    await tester.tap(find.byKey(const Key('chats_tab_favourites')));
    await tester.pumpAndSettle();
    expect(find.text('Alice'), findsOneWidget);

    await tester.tap(find.byKey(const Key('chats_tab_all')));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Alice'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Conversation'), findsOneWidget);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(harness.conversationRepository.deleteCalls, ['conversation-1']);
    expect(
      harness.container.read(favouritesProvider).isFavourite('user-1'),
      isFalse,
    );

    await tester.tap(find.byKey(const Key('chats_tab_favourites')));
    await tester.pumpAndSettle();
    expect(find.text('No favourites yet'), findsOneWidget);
  });

  testWidgets(
    'Chats fits 200px without overflow and keeps New Chat reachable',
    (tester) async {
      await _pumpChats(
        tester,
        size: const Size(200, 640),
        conversations: [
          _summary(id: 'conversation-1', userId: 'user-1', name: 'Alice'),
        ],
      );

      expect(tester.takeException(), isNull);

      expect(find.byKey(const Key('new_chat_fab')), findsOneWidget);

      await tester.tap(find.byKey(const Key('new_chat_fab')));
      await tester.pumpAndSettle();
      expect(find.text('New chat discovery'), findsOneWidget);
    },
  );
}

Future<_ChatsHarness> _pumpChats(
  WidgetTester tester, {
  Size size = const Size(400, 900),
  Brightness brightness = Brightness.light,
  List<FavouriteContact> favourites = const [],
  List<ConversationSummary> conversations = const [],
  ConversationSummary? createdConversation,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final theme = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF0051D5),
      brightness: brightness,
    ),
  );
  AppTheme.bindTheme(theme);

  final favouriteRepository = FakeFavouriteRepository(initial: favourites);
  final conversationRepository = _FakeConversationRepository(
    initial: conversations,
    created: createdConversation,
  );
  final container = ProviderContainer(
    overrides: [
      authNotifierProvider.overrideWith(_AuthenticatedNotifier.new),
      conversationRepositoryProvider.overrideWithValue(conversationRepository),
      favouriteRepositoryProvider.overrideWithValue(favouriteRepository),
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
        path: '/conversations/:id',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('Chat Screen'))),
      ),
      GoRoute(
        path: '/discovery',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('New chat discovery'))),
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
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));

  return _ChatsHarness(
    container: container,
    favouriteRepository: favouriteRepository,
    conversationRepository: conversationRepository,
  );
}

ConversationSummary _summary({
  required String id,
  required String userId,
  required String name,
}) {
  final now = DateTime.utc(2026, 10, 20, 10);
  return ConversationSummary(
    id: id,
    participant: ConversationParticipantSummary(
      id: userId,
      name: name,
      phone: '+1555000$userId',
    ),
    createdAt: now,
    updatedAt: now,
    lastActivityAt: now,
  );
}

class _ChatsHarness {
  const _ChatsHarness({
    required this.container,
    required this.favouriteRepository,
    required this.conversationRepository,
  });

  final ProviderContainer container;
  final FakeFavouriteRepository favouriteRepository;
  final _FakeConversationRepository conversationRepository;
}

class _FakeConversationRepository extends ConversationRepository {
  _FakeConversationRepository({this.initial = const [], this.created})
    : super(dio: Dio());

  final List<ConversationSummary> initial;
  final ConversationSummary? created;
  final List<String?> createTargets = [];
  final List<String> deleteCalls = [];

  @override
  Future<List<ConversationSummary>> listConversations() async => initial;

  @override
  Future<ConversationSummary> createOrGetConversation({
    String? targetUserId,
    String? targetPhone,
  }) async {
    createTargets.add(targetUserId);
    return created ??
        _summary(
          id: 'created-conversation',
          userId: targetUserId ?? 'unknown',
          name: 'Created peer',
        );
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    deleteCalls.add(conversationId);
  }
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
