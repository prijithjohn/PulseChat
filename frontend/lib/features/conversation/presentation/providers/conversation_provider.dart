import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/presence/presence_provider.dart';
import '../../../favourites/presentation/providers/favourites_provider.dart';
import '../../data/conversation_repository.dart';
import '../../domain/models/conversation_summary.dart';

enum ConversationFilter { all, unread, favourites }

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
    if (filter == ConversationFilter.favourites) return const [];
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

  /// Clear the unread badge for a conversation the user has just opened.
  ConversationListState markConversationRead(String conversationId) {
    final idx = conversations.indexWhere((c) => c.id == conversationId);
    if (idx == -1) return this;
    final conv = conversations[idx];
    if (conv.unreadCount == 0) return this;
    final updated = [...conversations];
    updated[idx] = conv.copyWith(unreadCount: 0);
    return copyWith(conversations: updated);
  }

  /// Refresh a row's preview/last-activity (and unread badge) for a message.
  ConversationListState withMessage({
    required String conversationId,
    required String messageId,
    required String senderId,
    required String currentUserId,
    required String body,
    required String status,
    required DateTime createdAt,
    required bool isDeleted,
    required bool isConversationActive,
  }) {
    final idx = conversations.indexWhere((c) => c.id == conversationId);
    if (idx == -1) return this;
    final conv = conversations[idx];
    final fromMe = senderId == currentUserId;
    final incrementUnread = !fromMe && !isConversationActive;
    final updated = [...conversations];
    updated[idx] = conv.copyWith(
      unreadCount: incrementUnread ? conv.unreadCount + 1 : conv.unreadCount,
      lastActivityAt: createdAt,
      lastMessage: LastMessagePreview(
        id: messageId,
        senderId: senderId,
        body: isDeleted ? '' : body,
        status: status,
        createdAt: createdAt,
        isDeleted: isDeleted,
      ),
    );
    return copyWith(conversations: updated);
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
      _seedPresence(list);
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
      _seedPresence([summary]);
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

  /// Insert or replace a row with a fresh server snapshot.
  ///
  /// Used when a brand-new conversation created by the peer arrives over
  /// WebSocket and the server snapshot (unread count, preview) is authoritative.
  void upsertSummary(ConversationSummary summary) {
    final others = state.conversations
        .where((c) => c.id != summary.id)
        .toList();
    state = state.copyWith(conversations: [summary, ...others]);
  }

  Future<bool> deleteConversation(String conversationId) async {
    try {
      final participantId = state.conversations
          .where((c) => c.id == conversationId)
          .firstOrNull
          ?.participant
          .id;
      await _repository.deleteConversation(conversationId);
      final updatedList = state.conversations
          .where((c) => c.id != conversationId)
          .toList();
      state = state.copyWith(conversations: updatedList);
      if (ref.mounted && participantId != null) {
        // The backend removes the favourite in the same transaction as the
        // conversation. Drop it locally too so the Favourites tab updates
        // without waiting for a reload.
        ref.read(favouritesProvider.notifier).forgetContact(participantId);
      }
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

  /// Clear the unread badge for a conversation the user has just opened.
  void markConversationRead(String conversationId) {
    state = state.markConversationRead(conversationId);
  }

  /// Forget the last-message preview after the user clears the chat.
  ///
  /// The shared server rows still exist for the peer, but this participant's
  /// inbox must stop showing a cleared preview immediately (without waiting
  /// for the next list refresh).
  void clearConversationPreview(String conversationId) {
    final idx = state.conversations.indexWhere((c) => c.id == conversationId);
    if (idx == -1) return;
    final updated = [...state.conversations];
    updated[idx] = updated[idx].copyWith(
      unreadCount: 0,
      clearLastMessage: true,
    );
    state = state.copyWith(conversations: updated);
  }

  /// Reflect a remote block/unblock on the cached participant snapshot.
  void setConversationBlocked(String conversationId, bool isBlocked) {
    final idx = state.conversations.indexWhere((c) => c.id == conversationId);
    if (idx == -1) return;
    final conv = state.conversations[idx];
    if (conv.participant.isBlocked == isBlocked) return;
    final updated = [...state.conversations];
    updated[idx] = conv.copyWith(
      participant: conv.participant.copyWith(isBlocked: isBlocked),
    );
    state = state.copyWith(conversations: updated);
  }

  /// Refresh the row preview/badge after a message is sent or received.
  void applyMessageToSummary({
    required String conversationId,
    required String messageId,
    required String senderId,
    required String currentUserId,
    required String body,
    required String status,
    required DateTime createdAt,
    required bool isDeleted,
    required bool isConversationActive,
  }) {
    state = state.withMessage(
      conversationId: conversationId,
      messageId: messageId,
      senderId: senderId,
      currentUserId: currentUserId,
      body: body,
      status: status,
      createdAt: createdAt,
      isDeleted: isDeleted,
      isConversationActive: isConversationActive,
    );
  }

  /// Seed the app-wide presence store from a fresh conversation snapshot.
  void _seedPresence(List<ConversationSummary> list) {
    final map = <String, PresenceStatus>{};
    for (final conv in list) {
      final participant = conv.participant;
      map[participant.id] = participant.inCall
          ? PresenceStatus.inCall
          : (participant.isOnline
                ? PresenceStatus.online
                : PresenceStatus.offline);
    }
    ref.read(presenceProvider.notifier).seed(map);
  }
}

final conversationListProvider =
    NotifierProvider<ConversationListNotifier, ConversationListState>(
      ConversationListNotifier.new,
    );
