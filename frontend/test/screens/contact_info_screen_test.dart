import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/call/domain/models/call_state.dart';
import 'package:pulsechat/features/call/presentation/providers/call_provider.dart';
import 'package:pulsechat/features/conversation/data/conversation_repository.dart';
import 'package:pulsechat/features/conversation/data/message_repository.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_participant_summary.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_summary.dart';
import 'package:pulsechat/features/conversation/presentation/providers/conversation_provider.dart';
import 'package:pulsechat/features/conversation/presentation/providers/message_provider.dart';
import 'package:pulsechat/features/conversation/presentation/screens/contact_info_screen.dart';
import 'package:pulsechat/features/favourites/domain/models/favourite_contact.dart';
import 'package:pulsechat/features/favourites/presentation/providers/favourites_provider.dart';
import 'package:pulsechat/features/user/data/user_repository.dart';
import 'package:pulsechat/features/user/domain/models/blocked_user.dart';
import 'package:pulsechat/features/user/presentation/providers/user_provider.dart';

import '../support/fake_favourite_repository.dart';

const _conversationId = 'conversation-1';

void main() {
  testWidgets('contact info shows the profile and opens conversation search', (
    tester,
  ) async {
    await _pumpContact(tester);

    expect(find.text('Contact Info'), findsOneWidget);
    expect(find.text('Peer One'), findsOneWidget);
    expect(find.text('+15550002222'), findsOneWidget);
    expect(find.text('Available for a chat'), findsOneWidget);
    expect(find.byKey(const Key('contact_voice_call')), findsOneWidget);
    expect(find.byKey(const Key('contact_video_call')), findsOneWidget);
    expect(find.byKey(const Key('contact_clear_chat')), findsOneWidget);
    expect(find.byKey(const Key('contact_block_toggle')), findsOneWidget);
    expect(find.byKey(const Key('contact_delete_chat')), findsOneWidget);

    await tester.tap(find.byKey(const Key('contact_search')));
    await tester.pumpAndSettle();
    expect(find.text('Search Screen'), findsOneWidget);
  });

  testWidgets('voice and video use the real call action without duplicates', (
    tester,
  ) async {
    final harness = await _pumpContact(tester);

    await tester.tap(find.byKey(const Key('contact_voice_call')));
    await tester.pumpAndSettle();
    expect(find.text('Call Screen'), findsOneWidget);
    expect(harness.calls, hasLength(1));
    expect(harness.calls.single.isVideo, isFalse);
    expect(harness.calls.single.userId, 'peer-1');

    // Return to the contact sheet and tap video while the call is still
    // engaged: it must reopen the active call, not start a second one.
    harness.router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact_video_call')));
    await tester.pumpAndSettle();
    expect(find.text('Call Screen'), findsOneWidget);
    expect(harness.calls, hasLength(1));
  });

  testWidgets('clear chat is confirmed, then clears preview and cache', (
    tester,
  ) async {
    final harness = await _pumpContact(tester, withLastMessage: true);

    expect(
      harness.container
          .read(conversationListProvider)
          .conversations
          .single
          .lastMessage,
      isNotNull,
    );

    await tester.tap(find.byKey(const Key('contact_clear_chat')));
    await tester.pump();
    expect(find.text('Clear chat?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm_clear_chat')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(harness.messageRepository.clearCalls, 1);
    expect(harness.messageRepository.deleteCachedCalls, 1);
    expect(harness.messageRepository.deletePendingCalls, 1);
    final row = harness.container
        .read(conversationListProvider)
        .conversations
        .single;
    expect(row.lastMessage, isNull);
    expect(row.unreadCount, 0);
    expect(find.text('Chat cleared.'), findsOneWidget);
  });

  testWidgets('delete chat also clears the contact from favourites', (
    tester,
  ) async {
    final harness = await _pumpContact(
      tester,
      initialFavourites: [buildFavourite(userId: 'peer-1', name: 'Peer One')],
    );
    expect(
      harness.container.read(favouritesProvider).isFavourite('peer-1'),
      isTrue,
    );

    await tester.tap(find.byKey(const Key('contact_delete_chat')));
    await tester.pump();
    expect(find.text('Delete chat?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm_delete_chat')));
    await tester.pumpAndSettle();

    expect(harness.conversationRepository.deleteCalls, 1);
    expect(find.text('Chats Home'), findsOneWidget);
    expect(
      harness.container.read(conversationListProvider).conversations,
      isEmpty,
    );
    expect(
      harness.container.read(favouritesProvider).isFavourite('peer-1'),
      isFalse,
    );
    expect(harness.container.read(favouritesProvider).favourites, isEmpty);
  });

  testWidgets('block and unblock persist remotely and update the contact', (
    tester,
  ) async {
    final harness = await _pumpContact(tester);

    await tester.tap(find.byKey(const Key('contact_block_toggle')));
    await tester.pump();
    expect(find.text('Block contact?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm_block_contact')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(harness.userRepository.blockCalls, ['peer-1']);
    var row = harness.container
        .read(conversationListProvider)
        .conversations
        .single;
    expect(row.participant.isBlocked, isTrue);
    expect(find.text('Contact blocked.'), findsOneWidget);
    expect(
      find.text('Peer One is blocked. Unblock to call or message.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('contact_block_toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(harness.userRepository.unblockCalls, ['peer-1']);
    row = harness.container.read(conversationListProvider).conversations.single;
    expect(row.participant.isBlocked, isFalse);
    expect(find.text('Contact unblocked.'), findsOneWidget);
  });

  testWidgets('favourite action adds and removes through the repository', (
    tester,
  ) async {
    final harness = await _pumpContact(tester);

    expect(find.text('Add to favourites'), findsOneWidget);
    await tester.tap(find.byKey(const Key('contact_favourite_toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(harness.favouriteRepository.addCalls, ['peer-1']);
    expect(find.text('Remove from favourites'), findsOneWidget);
    expect(find.text('Added to favourites.'), findsOneWidget);
    expect(
      harness.container.read(favouritesProvider).isFavourite('peer-1'),
      isTrue,
    );

    await tester.tap(find.byKey(const Key('contact_favourite_toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.pump(const Duration(milliseconds: 300));

    expect(harness.favouriteRepository.removeCalls, ['peer-1']);
    expect(find.text('Add to favourites'), findsOneWidget);
    expect(find.text('Removed from favourites.'), findsOneWidget);
    expect(
      harness.container.read(favouritesProvider).isFavourite('peer-1'),
      isFalse,
    );
  });

  testWidgets('existing favourite state is loaded from the backend', (
    tester,
  ) async {
    final harness = await _pumpContact(
      tester,
      initialFavourites: [
        buildFavourite(
          userId: 'peer-1',
          name: 'Peer One',
          phone: '+15550002222',
        ),
      ],
    );

    expect(harness.favouriteRepository.listCalls, 1);
    expect(find.text('Remove from favourites'), findsOneWidget);
    expect(find.text('Add to favourites'), findsNothing);

    await tester.tap(find.byKey(const Key('contact_favourite_toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(harness.favouriteRepository.removeCalls, ['peer-1']);
    expect(find.text('Add to favourites'), findsOneWidget);
  });

  testWidgets('failed favourite request keeps the previous state', (
    tester,
  ) async {
    final harness = await _pumpContact(tester);
    harness.favouriteRepository.addError = 'Cannot favourite a blocked user.';

    await tester.tap(find.byKey(const Key('contact_favourite_toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Cannot favourite a blocked user.'), findsOneWidget);
    expect(find.text('Add to favourites'), findsOneWidget);
    expect(
      harness.container.read(favouritesProvider).isFavourite('peer-1'),
      isFalse,
    );
  });

  testWidgets('favourite request prevents duplicate taps while in flight', (
    tester,
  ) async {
    final harness = await _pumpContact(tester);
    harness.favouriteRepository.addCompleter = Completer();

    await tester.tap(find.byKey(const Key('contact_favourite_toggle')));
    await tester.pump();
    expect(harness.favouriteRepository.addCalls, ['peer-1']);

    await tester.tap(find.byKey(const Key('contact_favourite_toggle')));
    await tester.pump();
    expect(harness.favouriteRepository.addCalls, ['peer-1']);
    expect(harness.container.read(favouritesProvider).isBusy('peer-1'), isTrue);

    harness.favouriteRepository.addCompleter!.complete(
      buildFavourite(userId: 'peer-1', name: 'Peer One'),
    );
    harness.favouriteRepository.addCompleter = null;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Remove from favourites'), findsOneWidget);
    expect(
      harness.container.read(favouritesProvider).isBusy('peer-1'),
      isFalse,
    );
  });
}

Future<_ContactHarness> _pumpContact(
  WidgetTester tester, {
  bool withLastMessage = false,
  List<FavouriteContact> initialFavourites = const [],
}) async {
  tester.view.physicalSize = const Size(400, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final now = DateTime.utc(2026, 10, 20, 10);
  final summary = ConversationSummary(
    id: _conversationId,
    participant: const ConversationParticipantSummary(
      id: 'peer-1',
      name: 'Peer One',
      phone: '+15550002222',
      bio: 'Available for a chat',
    ),
    unreadCount: withLastMessage ? 2 : 0,
    createdAt: now,
    updatedAt: now,
    lastActivityAt: now,
    lastMessage: withLastMessage
        ? LastMessagePreview(
            id: 'message-1',
            senderId: 'peer-1',
            body: 'Old message',
            status: 'sent',
            createdAt: now,
          )
        : null,
  );

  final messageRepository = _FakeMessageRepository();
  final conversationRepository = _FakeConversationRepository();
  final userRepository = _FakeUserRepository();
  final favouriteRepository = FakeFavouriteRepository(
    initial: initialFavourites,
  );
  final calls = <({String userId, bool isVideo})>[];
  final container = ProviderContainer(
    overrides: [
      authNotifierProvider.overrideWith(_UnauthenticatedNotifier.new),
      messageRepositoryProvider.overrideWithValue(messageRepository),
      conversationRepositoryProvider.overrideWithValue(conversationRepository),
      userRepositoryProvider.overrideWithValue(userRepository),
      favouriteRepositoryProvider.overrideWithValue(favouriteRepository),
      callProvider.overrideWith(() => _FakeCallNotifier(calls)),
    ],
  );
  addTearDown(container.dispose);
  container.read(conversationListProvider.notifier).upsertSummary(summary);

  final router = GoRouter(
    initialLocation: '/conversations/$_conversationId/info',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('Chats Home'))),
      ),
      GoRoute(
        path: '/conversations/:id/info',
        builder: (context, state) =>
            ContactInfoScreen(conversationId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/conversations/:id/search',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('Search Screen'))),
      ),
      GoRoute(
        path: '/call/:id',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('Call Screen'))),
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

  return _ContactHarness(
    container: container,
    router: router,
    calls: calls,
    messageRepository: messageRepository,
    conversationRepository: conversationRepository,
    userRepository: userRepository,
    favouriteRepository: favouriteRepository,
  );
}

class _ContactHarness {
  _ContactHarness({
    required this.container,
    required this.router,
    required this.calls,
    required this.messageRepository,
    required this.conversationRepository,
    required this.userRepository,
    required this.favouriteRepository,
  });

  final ProviderContainer container;
  final GoRouter router;
  final List<({String userId, bool isVideo})> calls;
  final _FakeMessageRepository messageRepository;
  final _FakeConversationRepository conversationRepository;
  final _FakeUserRepository userRepository;
  final FakeFavouriteRepository favouriteRepository;
}

class _FakeMessageRepository extends MessageRepository {
  _FakeMessageRepository() : super(dio: Dio());

  int clearCalls = 0;
  int deleteCachedCalls = 0;
  int deletePendingCalls = 0;

  @override
  Future<void> clearChat({required String conversationId}) async {
    clearCalls++;
  }

  @override
  Future<void> deleteCachedMessages(String conversationId) async {
    deleteCachedCalls++;
  }

  @override
  Future<void> deletePendingOutgoingMessages(String conversationId) async {
    deletePendingCalls++;
  }
}

class _FakeConversationRepository extends ConversationRepository {
  _FakeConversationRepository() : super(dio: Dio());

  int deleteCalls = 0;

  @override
  Future<List<ConversationSummary>> listConversations() async => const [];

  @override
  Future<void> deleteConversation(String conversationId) async {
    deleteCalls++;
  }
}

class _FakeUserRepository extends UserRepository {
  _FakeUserRepository() : super(dio: Dio());

  final List<String> blockCalls = [];
  final List<String> unblockCalls = [];

  @override
  Future<BlockedUser> blockUser(String blockedUserId) async {
    blockCalls.add(blockedUserId);
    return BlockedUser(
      id: 'block-1',
      blockedUserId: blockedUserId,
      name: 'Peer One',
      phone: '+15550002222',
      createdAt: DateTime.utc(2026, 10, 20),
    );
  }

  @override
  Future<void> unblockUser(String blockedUserId) async {
    unblockCalls.add(blockedUserId);
  }
}

class _FakeCallNotifier extends CallNotifier {
  _FakeCallNotifier(this.calls);

  final List<({String userId, bool isVideo})> calls;

  @override
  CallState build() => const CallState();

  @override
  Future<void> initiateCall({
    required String conversationId,
    required String targetUserId,
    required String targetUserName,
    required bool isVideo,
  }) async {
    calls.add((userId: targetUserId, isVideo: isVideo));
    state = CallState(
      status: CallStatus.calling,
      conversationId: conversationId,
      peerId: targetUserId,
      peerName: targetUserName,
      isVideo: isVideo,
    );
  }
}

class _UnauthenticatedNotifier extends AuthNotifier {
  @override
  AuthState build() => AuthState.unauthenticated();
}
