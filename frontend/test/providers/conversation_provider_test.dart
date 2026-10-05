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
  });
}
