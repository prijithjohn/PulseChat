import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_participant_summary.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_summary.dart';
import 'package:pulsechat/features/conversation/presentation/providers/conversation_provider.dart';

void main() {
  group('Conversation Provider & State Tests', () {
    test('ConversationListState initial state is clean', () {
      const state = ConversationListState();
      expect(state.conversations, isEmpty);
      expect(state.isLoading, isFalse);
      expect(state.errorMessage, isNull);
      expect(state.filter, ConversationFilter.all);
      expect(state.searchQuery, isEmpty);
    });

    test(
      'ConversationListState filtering works for unread and search query',
      () {
        final now = DateTime.now();
        final conv1 = ConversationSummary(
          id: 'c1',
          participant: const ConversationParticipantSummary(
            id: 'u1',
            name: 'Sarah Jenkins',
            phone: '+15551111111',
          ),
          unreadCount: 2,
          createdAt: now,
          updatedAt: now,
          lastActivityAt: now,
        );

        final conv2 = ConversationSummary(
          id: 'c2',
          participant: const ConversationParticipantSummary(
            id: 'u2',
            name: 'David Chen',
            phone: '+15552222222',
          ),
          unreadCount: 0,
          createdAt: now,
          updatedAt: now,
          lastActivityAt: now,
        );

        final state = ConversationListState(conversations: [conv1, conv2]);

        // All filter
        expect(state.filteredConversations.length, 2);

        // Unread filter
        final unreadState = state.copyWith(filter: ConversationFilter.unread);
        expect(unreadState.filteredConversations.length, 1);
        expect(unreadState.filteredConversations.first.id, 'c1');

        // Search query
        final searchState = state.copyWith(searchQuery: 'chen');
        expect(searchState.filteredConversations.length, 1);
        expect(searchState.filteredConversations.first.id, 'c2');
      },
    );

    test('ProviderContainer reads conversationListProvider correctly', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final state = container.read(conversationListProvider);
      expect(state.conversations, isEmpty);
      expect(state.isLoading, isFalse);
    });

    test('upsertSummary inserts a new row and replaces an existing id', () {
      final now = DateTime.now();
      ConversationSummary conv(String id, String name) => ConversationSummary(
        id: id,
        participant: ConversationParticipantSummary(
          id: 'u-$id',
          name: name,
          phone: '+15550001234',
        ),
        createdAt: now,
        updatedAt: now,
        lastActivityAt: now,
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(conversationListProvider.notifier);

      notifier.upsertSummary(conv('c-a', 'Alpha'));
      expect(
        container.read(conversationListProvider).conversations.single.id,
        'c-a',
      );

      // Inserting a second row keeps the fresh snapshot positioned first.
      notifier.upsertSummary(conv('c-b', 'Beta'));
      expect(
        container.read(conversationListProvider).conversations.map((c) => c.id),
        ['c-b', 'c-a'],
      );

      // Re-upserting the same id replaces the stale row instead of duplicating.
      notifier.upsertSummary(conv('c-a', 'Alpha Updated'));
      final rows = container.read(conversationListProvider).conversations;
      expect(rows.map((c) => c.id), ['c-a', 'c-b']);
      expect(rows.first.participant.name, 'Alpha Updated');
    });

    test('markConversationRead clears only the opened row', () {
      final now = DateTime.now();
      ConversationSummary conv(String id, int unread) => ConversationSummary(
        id: id,
        participant: ConversationParticipantSummary(
          id: 'u-$id',
          name: 'User $id',
          phone: '+1555000000$id',
        ),
        unreadCount: unread,
        createdAt: now,
        updatedAt: now,
        lastActivityAt: now,
      );

      var state = ConversationListState(
        conversations: [conv('1', 3), conv('2', 1)],
      );
      state = state.markConversationRead('1');

      expect(state.conversations.firstWhere((c) => c.id == '1').unreadCount, 0);
      expect(state.conversations.firstWhere((c) => c.id == '2').unreadCount, 1);

      // Unknown ids are a no-op.
      final unchanged = state.markConversationRead('missing');
      expect(identical(unchanged, state), isTrue);
    });

    test('withMessage updates the preview and bumps unread when inactive', () {
      final now = DateTime.now();
      final base = ConversationListState(
        conversations: [
          ConversationSummary(
            id: 'c1',
            participant: const ConversationParticipantSummary(
              id: 'peer',
              name: 'Peer',
              phone: '+15551110000',
            ),
            unreadCount: 0,
            createdAt: now,
            updatedAt: now,
            lastActivityAt: now,
          ),
        ],
      );

      // Incoming while the chat is closed -> unread + preview updated.
      final incoming = base.withMessage(
        conversationId: 'c1',
        messageId: 'm1',
        senderId: 'peer',
        currentUserId: 'me',
        body: 'Hello there',
        status: 'delivered',
        createdAt: now.add(const Duration(seconds: 1)),
        isDeleted: false,
        isConversationActive: false,
      );
      expect(incoming.conversations.single.unreadCount, 1);
      expect(incoming.conversations.single.lastMessage?.body, 'Hello there');
      expect(incoming.conversations.single.lastMessage?.senderId, 'peer');

      // Incoming while the chat is open -> no unread bump, preview updated.
      final active = base.withMessage(
        conversationId: 'c1',
        messageId: 'm2',
        senderId: 'peer',
        currentUserId: 'me',
        body: 'While open',
        status: 'delivered',
        createdAt: now.add(const Duration(seconds: 2)),
        isDeleted: false,
        isConversationActive: true,
      );
      expect(active.conversations.single.unreadCount, 0);
      expect(active.conversations.single.lastMessage?.body, 'While open');

      // Own message -> never increments unread.
      final mine = base.withMessage(
        conversationId: 'c1',
        messageId: 'm3',
        senderId: 'me',
        currentUserId: 'me',
        body: 'My reply',
        status: 'sent',
        createdAt: now.add(const Duration(seconds: 3)),
        isDeleted: false,
        isConversationActive: true,
      );
      expect(mine.conversations.single.unreadCount, 0);
      expect(mine.conversations.single.lastMessage?.body, 'My reply');
    });

    test('clear preview and block snapshot affect only the target row', () {
      final now = DateTime.now();
      ConversationSummary conv(String id) => ConversationSummary(
        id: id,
        participant: ConversationParticipantSummary(
          id: 'u-$id',
          name: 'User $id',
          phone: '+1555000000$id',
        ),
        unreadCount: 2,
        createdAt: now,
        updatedAt: now,
        lastActivityAt: now,
        lastMessage: LastMessagePreview(
          id: 'm-$id',
          senderId: 'u-$id',
          body: 'Preview $id',
          status: 'sent',
          createdAt: now,
        ),
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(conversationListProvider.notifier);
      notifier.upsertSummary(conv('1'));
      notifier.upsertSummary(conv('2'));

      notifier.clearConversationPreview('1');
      var rows = container.read(conversationListProvider).conversations;
      final cleared = rows.firstWhere((c) => c.id == '1');
      final untouched = rows.firstWhere((c) => c.id == '2');
      expect(cleared.lastMessage, isNull);
      expect(cleared.unreadCount, 0);
      expect(untouched.lastMessage?.body, 'Preview 2');

      notifier.setConversationBlocked('1', true);
      rows = container.read(conversationListProvider).conversations;
      expect(rows.firstWhere((c) => c.id == '1').participant.isBlocked, isTrue);
      expect(
        rows.firstWhere((c) => c.id == '2').participant.isBlocked,
        isFalse,
      );
    });
  });
}
