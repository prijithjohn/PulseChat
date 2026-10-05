import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/conversation_repository.dart';
import '../../domain/models/conversation_summary.dart';

enum ConversationFilter { all, unread, offline }

class ConversationListState {
  final List<ConversationSummary> conversations;
  final bool isLoading;
  final String? errorMessage;
  final ConversationFilter filter;
  final String searchQuery;

  const ConversationListState({
    this.conversations = const [],
    this.isLoading = false,
    this.errorMessage,
    this.filter = ConversationFilter.all,
    this.searchQuery = '',
  });

  List<ConversationSummary> get filteredConversations {
    return conversations.where((c) {
      if (filter == ConversationFilter.unread && c.unreadCount == 0) {
        return false;
      }
      if (searchQuery.isNotEmpty) {
        final q = searchQuery.toLowerCase();
        final nameMatch = c.participant.name.toLowerCase().contains(q);
        final phoneMatch = c.participant.phone.toLowerCase().contains(q);
        return nameMatch || phoneMatch;
      }
      return true;
    }).toList();
  }

  ConversationListState copyWith({
    List<ConversationSummary>? conversations,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    ConversationFilter? filter,
    String? searchQuery,
  }) {
    return ConversationListState(
      conversations: conversations ?? this.conversations,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      filter: filter ?? this.filter,
      searchQuery: searchQuery ?? this.searchQuery,
    );
  }
}

final conversationRepositoryProvider = Provider<ConversationRepository>((ref) {
  return ConversationRepository();
});

class ConversationListNotifier extends Notifier<ConversationListState> {
  late final ConversationRepository _repository;

  @override
  ConversationListState build() {
    _repository = ref.read(conversationRepositoryProvider);
    return const ConversationListState();
  }

  Future<void> loadConversations() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final list = await _repository.listConversations();
      state = state.copyWith(
        conversations: list,
        isLoading: false,
        clearError: true,
      );
    } on DioException catch (e) {
      final msg = e.response?.data is Map && e.response?.data['detail'] != null
          ? e.response?.data['detail'].toString()
          : 'Failed to load conversations.';
      state = state.copyWith(isLoading: false, errorMessage: msg);
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'An unexpected error occurred.',
      );
    }
  }

  Future<ConversationSummary?> createOrOpenConversation({
    String? targetUserId,
    String? targetPhone,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final summary = await _repository.createOrGetConversation(
        targetUserId: targetUserId,
        targetPhone: targetPhone,
      );
      // Refresh list or upsert locally
      final updatedList = [
        summary,
        ...state.conversations.where((c) => c.id != summary.id),
      ];
      state = state.copyWith(
        conversations: updatedList,
        isLoading: false,
        clearError: true,
      );
      return summary;
    } on DioException catch (e) {
      final msg = e.response?.data is Map && e.response?.data['detail'] != null
          ? e.response?.data['detail'].toString()
          : 'Could not create conversation.';
      state = state.copyWith(isLoading: false, errorMessage: msg);
      return null;
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'An unexpected error occurred.',
      );
      return null;
    }
  }

  Future<bool> deleteConversation(String conversationId) async {
    try {
      await _repository.deleteConversation(conversationId);
      final updatedList = state.conversations
          .where((c) => c.id != conversationId)
          .toList();
      state = state.copyWith(conversations: updatedList);
      return true;
    } on DioException catch (e) {
      final msg = e.response?.data is Map && e.response?.data['detail'] != null
          ? e.response?.data['detail'].toString()
          : 'Failed to delete conversation.';
      state = state.copyWith(errorMessage: msg);
      return false;
    } catch (_) {
      state = state.copyWith(errorMessage: 'Failed to delete conversation.');
      return false;
    }
  }

  void setFilter(ConversationFilter filter) {
    state = state.copyWith(filter: filter);
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }
}

final conversationListProvider =
    NotifierProvider<ConversationListNotifier, ConversationListState>(
      ConversationListNotifier.new,
    );
