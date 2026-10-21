import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/domain/models/user_model.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/conversation/data/message_repository.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_participant_summary.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_summary.dart';
import 'package:pulsechat/features/conversation/domain/models/message_model.dart';
import 'package:pulsechat/features/conversation/presentation/providers/conversation_provider.dart';
import 'package:pulsechat/features/conversation/presentation/providers/message_provider.dart';
import 'package:pulsechat/features/conversation/presentation/screens/conversation_search_screen.dart';

const _conversationId = 'conversation-1';

void main() {
  testWidgets('search shows loading then watermark-scoped results', (
    tester,
  ) async {
    final repository = _FakeSearchRepository()
      ..gate = Completer<void>()
      ..results = [
        _message(id: 'm1', senderId: 'peer-1', body: 'Hello there'),
        _message(id: 'm2', senderId: 'me-1', body: 'Hello back'),
      ];
    await _pumpSearch(tester, repository);

    await tester.enterText(
      find.byKey(const Key('conversation-search-field')),
      'hello',
    );
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(repository.searchCalls, 1);
    expect(repository.lastQuery, 'hello');

    repository.gate!.complete();
    await tester.pump();
    await tester.pump();

    expect(find.text('2 messages'), findsOneWidget);
    expect(find.byKey(const Key('search-result-m1')), findsOneWidget);
    expect(find.text('Peer One'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);

    await tester.tap(find.byKey(const Key('search-result-m1')));
    await tester.pumpAndSettle();
    expect(find.text('Chat Screen'), findsOneWidget);
  });

  testWidgets('search reports empty results with the entered term', (
    tester,
  ) async {
    final repository = _FakeSearchRepository();
    await _pumpSearch(tester, repository);

    await tester.enterText(
      find.byKey(const Key('conversation-search-field')),
      'zzz',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(find.text('No messages found'), findsOneWidget);
    expect(
      find.text('No results for “zzz”. Try a different word.'),
      findsOneWidget,
    );
  });

  testWidgets('search reports a server error and retries', (tester) async {
    final repository = _FakeSearchRepository()
      ..error = DioException(
        requestOptions: RequestOptions(path: '/messages/search'),
        response: Response(
          requestOptions: RequestOptions(path: '/messages/search'),
          statusCode: 503,
          data: {'detail': 'Search is temporarily unavailable.'},
        ),
      );
    await _pumpSearch(tester, repository);

    await tester.enterText(
      find.byKey(const Key('conversation-search-field')),
      'hello',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(find.text('Search failed'), findsOneWidget);
    expect(find.text('Search is temporarily unavailable.'), findsOneWidget);

    repository
      ..error = null
      ..results = [_message(id: 'm3', senderId: 'peer-1', body: 'hello')];
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('search-result-m3')), findsOneWidget);
  });
}

Future<_SearchHarness> _pumpSearch(
  WidgetTester tester,
  _FakeSearchRepository repository,
) async {
  final now = DateTime.utc(2026, 10, 20, 10);
  final summary = ConversationSummary(
    id: _conversationId,
    participant: const ConversationParticipantSummary(
      id: 'peer-1',
      name: 'Peer One',
      phone: '+15550002222',
    ),
    createdAt: now,
    updatedAt: now,
    lastActivityAt: now,
  );
  final container = ProviderContainer(
    overrides: [
      messageRepositoryProvider.overrideWithValue(repository),
      conversationListProvider.overrideWith(
        () => _SeededConversationNotifier(summary),
      ),
      authNotifierProvider.overrideWith(_AuthenticatedNotifier.new),
    ],
  );
  addTearDown(container.dispose);

  final router = GoRouter(
    initialLocation: '/conversations/$_conversationId/search',
    routes: [
      GoRoute(
        path: '/conversations/:id/search',
        builder: (context, state) => ConversationSearchScreen(
          conversationId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/conversations/:id',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('Chat Screen'))),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0051D5)),
        ),
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return _SearchHarness(container: container, router: router);
}

class _SearchHarness {
  _SearchHarness({required this.container, required this.router});

  final ProviderContainer container;
  final GoRouter router;
}

MessageModel _message({
  required String id,
  required String senderId,
  required String body,
}) => MessageModel(
  id: id,
  conversationId: _conversationId,
  senderId: senderId,
  clientMessageId: 'client-$id',
  sequence: int.parse(id.substring(1)),
  body: body,
  status: 'sent',
  createdAt: DateTime.utc(2026, 10, 20, 10),
);

class _FakeSearchRepository extends MessageRepository {
  _FakeSearchRepository() : super(dio: Dio());

  List<MessageModel> results = const [];
  bool hasMore = false;
  Object? error;
  Completer<void>? gate;
  int searchCalls = 0;
  String? lastQuery;

  @override
  Future<({List<MessageModel> items, bool hasMore})> searchMessages({
    required String conversationId,
    required String query,
    int limit = 50,
  }) async {
    searchCalls++;
    lastQuery = query;
    final pending = gate;
    if (pending != null) await pending.future;
    final failure = error;
    if (failure != null) throw failure;
    return (items: results, hasMore: hasMore);
  }
}

class _SeededConversationNotifier extends ConversationListNotifier {
  _SeededConversationNotifier(this.summary);

  final ConversationSummary summary;

  @override
  ConversationListState build() =>
      ConversationListState(conversations: [summary]);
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
