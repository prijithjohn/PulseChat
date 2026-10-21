import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/domain/models/user_model.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/conversation/data/conversation_repository.dart';
import 'package:pulsechat/features/conversation/data/message_repository.dart';
import 'package:pulsechat/features/conversation/data/ws_service.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_participant_summary.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_summary.dart';
import 'package:pulsechat/features/conversation/domain/models/message_model.dart';
import 'package:pulsechat/features/conversation/presentation/providers/conversation_provider.dart';
import 'package:pulsechat/features/conversation/presentation/providers/message_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MessageNotifier realtime delivery', () {
    test(
      'applies incoming messages immediately and ignores duplicate events',
      () async {
        final repository = _FakeMessageRepository();
        final socket = _FakeWsService();
        final container = _createContainer(repository, socket);
        addTearDown(container.dispose);
        final message = _message(sequence: 1, id: 'message-1');

        socket.emit('message.created', message);
        socket.emit('message.created', message);
        await Future<void>.delayed(Duration.zero);

        final messages = container
            .read(messageNotifierProvider)['conversation-1']!
            .messages;
        expect(messages, hasLength(1));
        expect(messages.single.id, 'message-1');
      },
    );

    test(
      'adds a peer-created conversation when its first message arrives',
      () async {
        final repository = _FakeMessageRepository();
        final socket = _FakeWsService();
        final now = DateTime.utc(2026, 10, 18);
        final summary = ConversationSummary(
          id: 'conversation-9',
          participant: const ConversationParticipantSummary(
            id: 'peer-1',
            name: 'Peer One',
            phone: '+15550002222',
          ),
          unreadCount: 1,
          createdAt: now,
          updatedAt: now,
          lastActivityAt: now,
          lastMessage: LastMessagePreview(
            id: 'message-1',
            senderId: 'peer-1',
            body: 'Message 1',
            status: 'sent',
            createdAt: now,
          ),
        );
        final container = _createContainer(
          repository,
          socket,
          conversationSummaries: [summary],
        );
        addTearDown(container.dispose);

        final message = _message(
          sequence: 1,
          id: 'message-1',
          conversationId: 'conversation-9',
        );
        socket.emit('message.created', message);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        final conversations = container
            .read(conversationListProvider)
            .conversations;
        expect(conversations.map((c) => c.id), contains('conversation-9'));
        final row = conversations.firstWhere((c) => c.id == 'conversation-9');
        expect(row.unreadCount, 1);
        expect(row.lastMessage?.body, 'Message 1');
      },
    );

    test(
      'reconciles optimistic message with server event and REST response',
      () async {
        final repository = _FakeMessageRepository()..sendResponse = Completer();
        final socket = _FakeWsService();
        final container = _createContainer(repository, socket);
        addTearDown(container.dispose);
        final notifier = container.read(messageNotifierProvider.notifier);
        await notifier.initConversation('conversation-1');

        final send = notifier.sendMessage(
          conversationId: 'conversation-1',
          body: 'Hello',
          currentUserId: 'user-1',
        );
        final optimistic = container
            .read(messageNotifierProvider)['conversation-1']!
            .messages
            .single;
        final canonical = _message(
          sequence: 8,
          id: 'message-8',
          clientMessageId: optimistic.clientMessageId,
          senderId: 'user-1',
        );

        socket.emit('message.created', canonical);
        repository.sendResponse!.complete(canonical);
        await send;

        final messages = container
            .read(messageNotifierProvider)['conversation-1']!
            .messages;
        expect(messages, hasLength(1));
        expect(messages.single.id, 'message-8');
        expect(messages.single.sequence, 8);
      },
    );

    test('recovers missing server sequences after reconnect', () async {
      final first = _message(sequence: 4, id: 'message-4');
      final next = _message(sequence: 5, id: 'message-5');
      final repository = _FakeMessageRepository()..messages = [first];
      final socket = _FakeWsService();
      final container = _createContainer(repository, socket);
      addTearDown(container.dispose);
      final notifier = container.read(messageNotifierProvider.notifier);

      await notifier.initConversation('conversation-1');
      repository.messages.add(next);
      socket.simulateReconnect();
      await repository.catchupRequested.future;
      await Future<void>.delayed(Duration.zero);

      final messages = container
          .read(messageNotifierProvider)['conversation-1']!
          .messages;
      expect(messages.map((message) => message.sequence), [4, 5]);
      expect(repository.requestedAfterSequences, contains(4));
    });

    test(
      'recovers a sequence gap when a WebSocket event races catch-up',
      () async {
        final first = _message(sequence: 4, id: 'message-4');
        final missing = _message(sequence: 5, id: 'message-5');
        final delivered = _message(sequence: 6, id: 'message-6');
        final repository = _FakeMessageRepository()..messages = [first];
        final socket = _FakeWsService();
        final container = _createContainer(repository, socket);
        addTearDown(container.dispose);
        final notifier = container.read(messageNotifierProvider.notifier);
        await notifier.initConversation('conversation-1');

        repository.messages = [first, missing, delivered];
        repository.catchupGate = Completer<void>();
        final recovered = Completer<void>();
        container.listen(messageNotifierProvider, (_, next) {
          final sequences = next['conversation-1']?.messages
              .map((message) => message.sequence)
              .toList();
          if (sequences != null && sequences.toSet().containsAll([4, 5, 6])) {
            if (!recovered.isCompleted) recovered.complete();
          }
        });

        socket.simulateReconnect();
        await repository.catchupRequested.future;
        socket.emit('message.created', delivered);
        repository.catchupGate!.complete();
        await recovered.future;

        final messages = container
            .read(messageNotifierProvider)['conversation-1']!
            .messages;
        expect(messages.map((message) => message.sequence), [4, 5, 6]);
        expect(messages.map((message) => message.id).toSet(), {
          'message-4',
          'message-5',
          'message-6',
        });
      },
    );

    test(
      'catches up when a WebSocket event precedes the initial REST response',
      () async {
        final first = _message(sequence: 4, id: 'message-4');
        final missing = _message(sequence: 5, id: 'message-5');
        final delivered = _message(sequence: 6, id: 'message-6');
        final repository = _FakeMessageRepository()
          ..messages = [first]
          ..initialLoadGate = Completer<void>();
        final socket = _FakeWsService();
        final container = _createContainer(repository, socket);
        addTearDown(container.dispose);
        final recovered = Completer<void>();
        container.listen(messageNotifierProvider, (_, next) {
          final sequences = next['conversation-1']?.messages
              .map((message) => message.sequence)
              .toList();
          if (sequences != null && sequences.toSet().containsAll([4, 5, 6])) {
            if (!recovered.isCompleted) recovered.complete();
          }
        });

        final loading = container
            .read(messageNotifierProvider.notifier)
            .initConversation('conversation-1');
        await repository.initialLoadStarted.future;
        repository.messages = [first, missing, delivered];
        socket.emit('message.created', delivered);
        repository.initialLoadGate!.complete();
        await loading;
        await repository.catchupRequested.future;
        await recovered.future;

        final messages = container
            .read(messageNotifierProvider)['conversation-1']!
            .messages;
        expect(messages.map((message) => message.sequence), [4, 5, 6]);
      },
    );

    test(
      'restores the same pending client ID when a conversation is reopened',
      () async {
        final repository = _FakeMessageRepository()
          ..pendingQueue.add('persisted-client-id');
        final socket = _FakeWsService()..connectOnStart = false;
        final container = _createContainer(repository, socket);
        addTearDown(container.dispose);

        await container
            .read(messageNotifierProvider.notifier)
            .initConversation('conversation-1');

        final restored = container
            .read(messageNotifierProvider)['conversation-1']!
            .messages
            .single;
        expect(restored.clientMessageId, 'persisted-client-id');
        expect(restored.id, 'optimistic-persisted-client-id');
        expect(restored.status, 'queued');
        expect(restored.body, 'Queued message');
      },
    );

    test(
      'applies delivered and read receipts to the correct outgoing messages',
      () async {
        final outgoing = _message(
          sequence: 1,
          id: 'outgoing-1',
          senderId: 'user-1',
        );
        final incoming = _message(
          sequence: 2,
          id: 'incoming-2',
          senderId: 'peer-1',
        );
        final repository = _FakeMessageRepository()
          ..messages = [outgoing, incoming];
        final socket = _FakeWsService();
        final container = _createContainer(repository, socket);
        addTearDown(container.dispose);
        await container
            .read(messageNotifierProvider.notifier)
            .initConversation('conversation-1');

        socket.emitEvent('message.delivered', {
          'conversation_id': 'conversation-1',
          'client_message_id': outgoing.clientMessageId,
        });
        await Future<void>.delayed(Duration.zero);
        expect(
          container
              .read(messageNotifierProvider)['conversation-1']!
              .messages
              .first
              .status,
          'delivered',
        );

        socket.emitEvent('message.read', {
          'conversation_id': 'conversation-1',
          'reader_id': 'peer-1',
          'last_read_sequence': 2,
        });
        await Future<void>.delayed(Duration.zero);
        final messages = container
            .read(messageNotifierProvider)['conversation-1']!
            .messages;
        expect(messages.first.status, 'read');
        expect(messages.last.status, 'sent');
      },
    );

    test('queues failed sends locally and retries after reconnect', () async {
      final repository = _FakeMessageRepository()..sendFailures = 1;
      final socket = _FakeWsService();
      final container = _createContainer(repository, socket);
      addTearDown(container.dispose);
      final notifier = container.read(messageNotifierProvider.notifier);
      await notifier.initConversation('conversation-1');

      final sendFuture = notifier.sendMessage(
        conversationId: 'conversation-1',
        body: 'Queued message',
        currentUserId: 'user-1',
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(messageNotifierProvider)['conversation-1']!.messages,
        isNotEmpty,
      );
      expect(
        container
            .read(messageNotifierProvider)['conversation-1']!
            .messages
            .first
            .status,
        'queued',
      );

      repository.sendFailures = 0;
      repository.sendResponse = Completer<MessageModel>();
      socket.simulateReconnect();
      repository.sendResponse!.complete(
        _message(sequence: 10, id: 'message-10', senderId: 'user-1'),
      );
      await sendFuture;

      expect(repository.pendingQueue, isEmpty);
      expect(
        container
            .read(messageNotifierProvider)['conversation-1']!
            .messages
            .last
            .status,
        'sent',
      );
    });

    test('does not flush a queued message for a different account', () async {
      final repository = _FakeMessageRepository()
        ..pendingQueue.add('client-owned-by-user-1');
      final socket = _FakeWsService();
      final container = _createContainer(
        repository,
        socket,
        currentUserId: 'user-2',
      );
      addTearDown(container.dispose);

      await repository.pendingFetchCompleted.future;
      await Future<void>.delayed(Duration.zero);

      expect(repository.attemptedClientIds, isEmpty);
      expect(repository.pendingQueue, ['client-owned-by-user-1']);
    });

    test('does not queue a permanent send failure', () async {
      final repository = _FakeMessageRepository()
        ..sendException = _httpFailure(422);
      final container = _createContainer(repository, _FakeWsService());
      addTearDown(container.dispose);

      await container
          .read(messageNotifierProvider.notifier)
          .sendMessage(
            conversationId: 'conversation-1',
            body: 'Invalid message',
            currentUserId: 'user-1',
          );

      expect(repository.pendingQueue, isEmpty);
      expect(
        container
            .read(messageNotifierProvider)['conversation-1']!
            .messages
            .single
            .status,
        'failed',
      );
    });

    test('does not queue an authentication failure', () async {
      final repository = _FakeMessageRepository()
        ..sendException = _httpFailure(401);
      final container = _createContainer(repository, _FakeWsService());
      addTearDown(container.dispose);

      await container
          .read(messageNotifierProvider.notifier)
          .sendMessage(
            conversationId: 'conversation-1',
            body: 'Expired session message',
            currentUserId: 'user-1',
          );

      expect(repository.pendingQueue, isEmpty);
      expect(
        container
            .read(messageNotifierProvider)['conversation-1']!
            .messages
            .single
            .status,
        'failed',
      );
    });

    test('removes a queued message after a permanent retry failure', () async {
      final repository = _FakeMessageRepository()..sendFailures = 1;
      final socket = _FakeWsService();
      final container = _createContainer(repository, socket);
      addTearDown(container.dispose);
      final notifier = container.read(messageNotifierProvider.notifier);

      await notifier.sendMessage(
        conversationId: 'conversation-1',
        body: 'Forbidden message',
        currentUserId: 'user-1',
      );
      final clientMessageId = repository.pendingQueue.single;
      final permanentFailureShown = Completer<void>();
      container.listen(messageNotifierProvider, (_, next) {
        final messages = next['conversation-1']?.messages ?? const [];
        if (messages.any(
          (message) =>
              message.clientMessageId == clientMessageId &&
              message.status == 'failed',
        )) {
          if (!permanentFailureShown.isCompleted) {
            permanentFailureShown.complete();
          }
        }
      });
      repository.sendException = _httpFailure(403);
      socket.simulateReconnect();

      await repository.pendingFetchCompleted.future;
      await repository.pendingRemovalCompleted.future;
      await permanentFailureShown.future;

      expect(repository.pendingQueue, isEmpty);
      expect(repository.attemptedClientIds, [clientMessageId, clientMessageId]);
      expect(
        container
            .read(messageNotifierProvider)['conversation-1']!
            .messages
            .single
            .status,
        'failed',
      );
    });

    test('deletes a message and preserves the tombstone locally', () async {
      final first = _message(sequence: 1, id: 'message-1', senderId: 'user-1');
      final second = _message(sequence: 2, id: 'message-2', senderId: 'user-1');
      final repository = _FakeMessageRepository()..messages = [first, second];
      final container = _createContainer(repository, _FakeWsService());
      addTearDown(container.dispose);
      final notifier = container.read(messageNotifierProvider.notifier);
      await notifier.initConversation('conversation-1');

      await notifier.deleteMessage('conversation-1', 'message-1');

      expect(repository.deletedMessageIds, ['message-1']);
      final cached = repository.cachedMessages.last;
      expect(cached.id, 'message-1');
      expect(cached.isDeleted, isTrue);
      expect(cached.body, '[This message was deleted]');

      final messages = container
          .read(messageNotifierProvider)['conversation-1']!
          .messages;
      final deleted = messages.firstWhere(
        (message) => message.id == 'message-1',
      );
      expect(deleted.isDeleted, isTrue);
      expect(deleted.body, '[This message was deleted]');
      expect(deleted.deletedAt, isNotNull);

      final untouched = messages.firstWhere(
        (message) => message.id == 'message-2',
      );
      expect(untouched.isDeleted, isFalse);
    });
  });

  group('MessageNotifier clear chat', () {
    ConversationSummary summary() {
      final now = DateTime.utc(2026, 10, 20);
      return ConversationSummary(
        id: 'conversation-1',
        participant: const ConversationParticipantSummary(
          id: 'peer-1',
          name: 'Peer One',
          phone: '+15550002222',
        ),
        unreadCount: 2,
        createdAt: now,
        updatedAt: now,
        lastActivityAt: now,
        lastMessage: LastMessagePreview(
          id: 'message-3',
          senderId: 'peer-1',
          body: 'Message 3',
          status: 'sent',
          createdAt: now,
        ),
      );
    }

    test('clears the local copy only and ignores duplicate taps', () async {
      final repository = _FakeMessageRepository()
        ..messages = [
          _message(sequence: 1, id: 'message-1'),
          _message(sequence: 2, id: 'message-2'),
          _message(sequence: 3, id: 'message-3'),
        ];
      final container = _createContainer(
        repository,
        _FakeWsService(),
        conversationSummaries: [summary()],
      );
      addTearDown(container.dispose);

      await container
          .read(conversationListProvider.notifier)
          .loadConversations();
      final notifier = container.read(messageNotifierProvider.notifier);
      await notifier.initConversation('conversation-1');
      expect(
        notifier.getConversationState('conversation-1').messages,
        hasLength(3),
      );
      repository.pendingQueue.add('queued-1');

      repository.clearChatGate = Completer<void>();
      final first = notifier.clearChat('conversation-1');
      final second = notifier.clearChat('conversation-1');
      await Future<void>.delayed(Duration.zero);
      expect(repository.clearChatCalls, 1);
      repository.clearChatGate!.complete();
      expect(await first, isNull);
      expect(await second, isNull);

      expect(repository.deleteCachedCalls, 1);
      expect(repository.deletePendingCalls, 1);
      expect(repository.pendingQueue, isEmpty);
      expect(notifier.getConversationState('conversation-1').messages, isEmpty);

      final inbox = container
          .read(conversationListProvider)
          .conversations
          .firstWhere((c) => c.id == 'conversation-1');
      expect(inbox.unreadCount, 0);
      expect(inbox.lastMessage, isNull);

      // Messages created after the clear are still delivered on refresh.
      repository.messages = [_message(sequence: 4, id: 'message-4')];
      await notifier.loadMessages('conversation-1');
      expect(
        notifier
            .getConversationState('conversation-1')
            .messages
            .map((m) => m.id),
        ['message-4'],
      );
    });

    test('keeps the thread untouched when the clear request fails', () async {
      final repository = _FakeMessageRepository()
        ..messages = [_message(sequence: 1, id: 'message-1')]
        ..clearFails = true;
      final container = _createContainer(repository, _FakeWsService());
      addTearDown(container.dispose);

      final notifier = container.read(messageNotifierProvider.notifier);
      await notifier.initConversation('conversation-1');

      final error = await notifier.clearChat('conversation-1');

      expect(error, isNotNull);
      expect(repository.deleteCachedCalls, 0);
      expect(
        notifier.getConversationState('conversation-1').messages,
        hasLength(1),
      );
    });
  });
}

ProviderContainer _createContainer(
  _FakeMessageRepository repository,
  _FakeWsService socket, {
  String currentUserId = 'user-1',
  List<ConversationSummary> conversationSummaries = const [],
}) {
  final container = ProviderContainer(
    overrides: [
      messageNotifierProvider.overrideWith(
        () => MessageNotifier.forTesting(repository: repository, ws: socket),
      ),
      authNotifierProvider.overrideWith(
        () => _AuthenticatedAuthNotifier(currentUserId),
      ),
      conversationRepositoryProvider.overrideWith(
        (ref) => _FakeConversationRepository(conversationSummaries),
      ),
    ],
  );
  container.listen(messageNotifierProvider, (_, _) {});
  return container;
}

MessageModel _message({
  required int sequence,
  required String id,
  String? clientMessageId,
  String senderId = 'peer-1',
  String conversationId = 'conversation-1',
}) => MessageModel(
  id: id,
  conversationId: conversationId,
  senderId: senderId,
  clientMessageId: clientMessageId ?? 'client-$id',
  sequence: sequence,
  body: 'Message $sequence',
  status: 'sent',
  createdAt: DateTime.utc(2026, 10, 13),
);

class _AuthenticatedAuthNotifier extends AuthNotifier {
  _AuthenticatedAuthNotifier(this.userId);

  final String userId;

  @override
  AuthState build() => AuthState.authenticated(
    UserModel(
      id: userId,
      name: 'User One',
      email: 'user@example.com',
      phone: '+15550001111',
      isVerified: true,
      isActive: true,
      createdAt: DateTime.utc(2026),
    ),
  );
}

class _FakeConversationRepository extends ConversationRepository {
  _FakeConversationRepository(this.summaries) : super(dio: Dio());

  final List<ConversationSummary> summaries;
  int listCalls = 0;

  @override
  Future<List<ConversationSummary>> listConversations() async {
    listCalls++;
    return List<ConversationSummary>.of(summaries);
  }
}

class _FakeMessageRepository extends MessageRepository {
  _FakeMessageRepository() : super(dio: Dio());

  List<MessageModel> messages = [];
  int sendFailures = 0;
  DioException? sendException;
  String pendingOwnerId = 'user-1';
  final List<String> attemptedClientIds = [];
  final Completer<void> pendingFetchCompleted = Completer<void>();
  final Completer<void> pendingRemovalCompleted = Completer<void>();
  Completer<void>? catchupGate;
  Completer<void>? initialLoadGate;
  final Completer<void> initialLoadStarted = Completer<void>();
  Completer<MessageModel>? sendResponse;
  final Completer<void> catchupRequested = Completer<void>();
  final List<int?> requestedAfterSequences = [];
  final List<String> pendingQueue = <String>[];
  final List<String> deletedMessageIds = <String>[];
  final List<MessageModel> cachedMessages = <MessageModel>[];
  int clearChatCalls = 0;
  int deleteCachedCalls = 0;
  int deletePendingCalls = 0;
  bool clearFails = false;
  Completer<void>? clearChatGate;

  @override
  Future<void> clearChat({required String conversationId}) async {
    clearChatCalls++;
    final gate = clearChatGate;
    if (gate != null) await gate.future;
    if (clearFails) throw _httpFailure(500);
  }

  @override
  Future<void> deleteCachedMessages(String conversationId) async {
    deleteCachedCalls++;
    cachedMessages.clear();
  }

  @override
  Future<void> deletePendingOutgoingMessages(String conversationId) async {
    deletePendingCalls++;
    pendingQueue.clear();
  }

  @override
  Future<({List<MessageModel> items, bool hasMore, int? lastSequence})>
  listMessages({
    required String conversationId,
    int limit = 50,
    int? beforeSequence,
    int? afterSequence,
  }) async {
    final snapshot = List<MessageModel>.of(messages);
    if (afterSequence == null && beforeSequence == null) {
      if (!initialLoadStarted.isCompleted) initialLoadStarted.complete();
      final gate = initialLoadGate;
      if (gate != null) await gate.future;
    }
    requestedAfterSequences.add(afterSequence);
    if (afterSequence != null) {
      if (!catchupRequested.isCompleted) catchupRequested.complete();
      final gate = catchupGate;
      if (gate != null) await gate.future;
      final items = messages
          .where((message) => message.sequence > afterSequence)
          .toList();
      return (
        items: items,
        hasMore: false,
        lastSequence: items.isEmpty ? null : items.last.sequence,
      );
    }
    final items = beforeSequence == null
        ? snapshot
        : messages
              .where((message) => message.sequence < beforeSequence)
              .toList();
    return (
      items: items,
      hasMore: false,
      lastSequence: items.isEmpty ? null : items.last.sequence,
    );
  }

  @override
  Future<MessageModel> sendMessage({
    required String conversationId,
    required String clientMessageId,
    required String body,
  }) async {
    attemptedClientIds.add(clientMessageId);
    if (sendException != null) throw sendException!;
    if (sendFailures > 0) {
      sendFailures--;
      throw DioException(
        requestOptions: RequestOptions(
          path: '/api/v1/conversations/$conversationId/messages',
        ),
        type: DioExceptionType.connectionError,
      );
    }
    if (sendResponse == null) {
      return _message(
        sequence: 1,
        id: 'server-$clientMessageId',
        clientMessageId: clientMessageId,
        senderId: 'user-1',
      );
    }
    return sendResponse!.future;
  }

  @override
  Future<void> enqueueOutgoingMessage({
    required String conversationId,
    required String clientMessageId,
    required String body,
    required String currentUserId,
  }) async {
    pendingQueue.add(clientMessageId);
  }

  @override
  Future<
    List<
      ({
        String conversationId,
        String clientMessageId,
        String body,
        String currentUserId,
        DateTime createdAt,
      })
    >
  >
  getPendingOutgoingMessages() async {
    if (!pendingFetchCompleted.isCompleted) pendingFetchCompleted.complete();
    return pendingQueue
        .map(
          (clientMessageId) => (
            conversationId: 'conversation-1',
            clientMessageId: clientMessageId,
            body: 'Queued message',
            currentUserId: pendingOwnerId,
            createdAt: DateTime.utc(2026, 10, 13),
          ),
        )
        .toList();
  }

  @override
  Future<void> removePendingOutgoingMessage(String clientMessageId) async {
    pendingQueue.remove(clientMessageId);
    if (!pendingRemovalCompleted.isCompleted) {
      pendingRemovalCompleted.complete();
    }
  }

  @override
  Future<MessageModel> markDelivered({
    required String conversationId,
    required String messageId,
  }) async => messages.firstWhere((message) => message.id == messageId);

  @override
  Future<void> deleteMessage({
    required String conversationId,
    required String messageId,
  }) async {
    deletedMessageIds.add(messageId);
  }

  @override
  Future<void> cacheMessages({
    required String conversationId,
    required List<MessageModel> messages,
  }) async {
    cachedMessages.addAll(messages);
  }

  @override
  Future<void> markRead({
    required String conversationId,
    int? sequence,
  }) async {}
}

DioException _httpFailure(int statusCode) => DioException(
  requestOptions: RequestOptions(path: '/messages'),
  response: Response(
    requestOptions: RequestOptions(path: '/messages'),
    statusCode: statusCode,
  ),
);

class _FakeWsService extends WsService {
  _FakeWsService() : super('http://localhost', 'test-token');

  final _events = StreamController<Map<String, dynamic>>.broadcast();
  bool connectOnStart = true;

  @override
  Stream<Map<String, dynamic>> get events => _events.stream;

  @override
  Future<void> connect() async {
    if (connectOnStart) onConnected?.call();
  }

  void emit(String type, MessageModel message) {
    emitEvent(type, {
      'id': message.id,
      'conversation_id': message.conversationId,
      'sender_id': message.senderId,
      'client_message_id': message.clientMessageId,
      'sequence': message.sequence,
      'body': message.body,
      'status': message.status,
      'created_at': message.createdAt.toIso8601String(),
      'delivered_at': null,
      'read_at': null,
    });
  }

  void emitEvent(String type, Map<String, dynamic> payload) {
    _events.add({'type': type, 'payload': payload});
  }

  void simulateReconnect() {
    onDisconnected?.call(null);
    onConnected?.call();
  }

  @override
  void dispose() {
    unawaited(_events.close());
  }
}
