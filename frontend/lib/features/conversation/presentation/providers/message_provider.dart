import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/storage/token_storage.dart';
import '../../data/message_repository.dart';
import '../../data/ws_service.dart';
import '../../domain/models/message_model.dart';

// ──────────────────────────────────────────────────────────────────────────────
// State
// ──────────────────────────────────────────────────────────────────────────────

enum MessageSendStatus { idle, sending, error }

class MessageListState {
  final List<MessageModel> messages;
  final bool isLoading;
  final bool hasMore;
  final String? errorMessage;
  final MessageSendStatus sendStatus;
  final String? sendError;
  final bool isTyping;
  final bool peerOnline;

  const MessageListState({
    this.messages = const [],
    this.isLoading = false,
    this.hasMore = false,
    this.errorMessage,
    this.sendStatus = MessageSendStatus.idle,
    this.sendError,
    this.isTyping = false,
    this.peerOnline = false,
  });

  MessageListState copyWith({
    List<MessageModel>? messages,
    bool? isLoading,
    bool? hasMore,
    String? errorMessage,
    bool clearError = false,
    MessageSendStatus? sendStatus,
    String? sendError,
    bool clearSendError = false,
    bool? isTyping,
    bool? peerOnline,
  }) {
    return MessageListState(
      messages: messages ?? this.messages,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      sendStatus: sendStatus ?? this.sendStatus,
      sendError: clearSendError ? null : (sendError ?? this.sendError),
      isTyping: isTyping ?? this.isTyping,
      peerOnline: peerOnline ?? this.peerOnline,
    );
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// Providers
// ──────────────────────────────────────────────────────────────────────────────

final messageRepositoryProvider = Provider<MessageRepository>((ref) {
  return MessageRepository();
});

final messageNotifierProvider =
    NotifierProvider<MessageNotifier, Map<String, MessageListState>>(
  MessageNotifier.new,
);

// ──────────────────────────────────────────────────────────────────────────────
// Notifier
// ──────────────────────────────────────────────────────────────────────────────

class MessageNotifier extends Notifier<Map<String, MessageListState>> {
  late final MessageRepository _repo;
  WsService? _ws;
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  final _uuid = const Uuid();
  final Map<String, int> _oldestSequence = {};

  @override
  Map<String, MessageListState> build() {
    _repo = ref.watch(messageRepositoryProvider);
    _connectWs();
    ref.onDispose(() {
      _wsSub?.cancel();
      _ws?.dispose();
    });
    return const {};
  }

  MessageListState getConversationState(String conversationId) {
    return state[conversationId] ?? const MessageListState();
  }

  void _updateConversationState(
    String conversationId,
    MessageListState Function(MessageListState current) update,
  ) {
    final current = state[conversationId] ?? const MessageListState();
    final updated = update(current);
    state = {...state, conversationId: updated};
  }

  // ── REST ─────────────────────────────────────────────────────────────────────

  Future<void> initConversation(String conversationId) async {
    if (!state.containsKey(conversationId)) {
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(isLoading: true),
      );
    }
    await loadMessages(conversationId);
  }

  Future<void> loadMessages(String conversationId) async {
    _updateConversationState(
      conversationId,
      (s) => s.copyWith(isLoading: true, clearError: true),
    );
    try {
      final result = await _repo.listMessages(
        conversationId: conversationId,
        limit: 50,
      );
      if (result.items.isNotEmpty) {
        _oldestSequence[conversationId] = result.items.first.sequence;
      }
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(
          messages: result.items,
          hasMore: result.hasMore,
          isLoading: false,
        ),
      );
      _markInboundDelivered(conversationId, result.items);
      _markRead(conversationId);
    } on DioException catch (e) {
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(
          isLoading: false,
          errorMessage: _dioError(e, 'Failed to load messages.'),
        ),
      );
    } catch (_) {
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(
          isLoading: false,
          errorMessage: 'Unexpected error loading messages.',
        ),
      );
    }
  }

  Future<void> loadOlderMessages(String conversationId) async {
    final current = getConversationState(conversationId);
    if (current.isLoading || !current.hasMore) return;

    _updateConversationState(
      conversationId,
      (s) => s.copyWith(isLoading: true),
    );
    try {
      final beforeSeq = _oldestSequence[conversationId];
      final result = await _repo.listMessages(
        conversationId: conversationId,
        limit: 50,
        beforeSequence: beforeSeq,
      );
      if (result.items.isNotEmpty) {
        _oldestSequence[conversationId] = result.items.first.sequence;
        _updateConversationState(
          conversationId,
          (s) => s.copyWith(
            messages: [...result.items, ...s.messages],
            hasMore: result.hasMore,
            isLoading: false,
          ),
        );
      } else {
        _updateConversationState(
          conversationId,
          (s) => s.copyWith(isLoading: false, hasMore: false),
        );
      }
    } catch (_) {
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(isLoading: false),
      );
    }
  }

  Future<void> sendMessage({
    required String conversationId,
    required String body,
    required String currentUserId,
  }) async {
    if (body.trim().isEmpty || body.length > 144) return;

    final clientId = _uuid.v4();
    final now = DateTime.now().toUtc();
    final current = getConversationState(conversationId);

    final optimistic = MessageModel(
      id: 'optimistic-$clientId',
      conversationId: conversationId,
      senderId: currentUserId,
      clientMessageId: clientId,
      sequence: current.messages.isNotEmpty
          ? current.messages.last.sequence + 1
          : 1,
      body: body.trim(),
      status: 'sent',
      createdAt: now,
    );

    _updateConversationState(
      conversationId,
      (s) => s.copyWith(
        messages: [...s.messages, optimistic],
        sendStatus: MessageSendStatus.sending,
        clearSendError: true,
      ),
    );

    try {
      final sent = await _repo.sendMessage(
        conversationId: conversationId,
        clientMessageId: clientId,
        body: body.trim(),
      );
      _upsertMessage(conversationId, sent, replaceClientId: clientId);
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(sendStatus: MessageSendStatus.idle),
      );
    } on DioException catch (e) {
      final msg = _dioError(e, 'Failed to send message.');
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(
          messages:
              s.messages.where((m) => m.clientMessageId != clientId).toList(),
          sendStatus: MessageSendStatus.error,
          sendError: msg,
        ),
      );
    } catch (_) {
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(
          messages:
              s.messages.where((m) => m.clientMessageId != clientId).toList(),
          sendStatus: MessageSendStatus.error,
          sendError: 'Unexpected error. Please retry.',
        ),
      );
    }
  }

  void clearSendError(String conversationId) {
    _updateConversationState(
      conversationId,
      (s) => s.copyWith(
        clearSendError: true,
        sendStatus: MessageSendStatus.idle,
      ),
    );
  }

  // ── Typing signals ────────────────────────────────────────────────────────────

  void sendTypingStarted(String conversationId) {
    _ws?.send('typing.started', {'conversation_id': conversationId});
  }

  void sendTypingStopped(String conversationId) {
    _ws?.send('typing.stopped', {'conversation_id': conversationId});
  }

  // ── WebSocket ─────────────────────────────────────────────────────────────────

  Future<void> _connectWs() async {
    try {
      final token = await TokenStorage().getAccessToken();
      if (token == null) return;
      final baseUrl = ApiClient.instance.options.baseUrl;
      _ws = WsService(baseUrl, token);
      _wsSub = _ws!.events.listen(_onWsEvent);
      await _ws!.connect();
    } catch (_) {
      // WS failure is non-fatal.
    }
  }

  void _onWsEvent(Map<String, dynamic> event) {
    final type = event['type'] as String? ?? '';
    final payload = event['payload'] as Map<String, dynamic>? ?? {};

    if (type == 'message.created') {
      final msg = MessageModel.fromJson(payload);
      _upsertMessage(msg.conversationId, msg);
      _repo
          .markDelivered(
            conversationId: msg.conversationId,
            messageId: msg.id,
          )
          .ignore();
      _markRead(msg.conversationId);
    } else if (type == 'message.delivered') {
      final convId = payload['conversation_id'] as String?;
      final clientId = payload['client_message_id'] as String?;
      if (convId != null && clientId != null) {
        _updateConversationState(convId, (s) {
          final updated = s.messages.map((m) {
            if (m.clientMessageId == clientId && m.status == 'sent') {
              return m.copyWith(status: 'delivered');
            }
            return m;
          }).toList();
          return s.copyWith(messages: updated);
        });
      }
    } else if (type == 'message.read') {
      final convId = payload['conversation_id'] as String?;
      final lastReadSeq = payload['last_read_sequence'] as int?;
      if (convId != null && lastReadSeq != null) {
        _updateConversationState(convId, (s) {
          final updated = s.messages.map((m) {
            if (m.sequence <= lastReadSeq && m.status != 'read') {
              return m.copyWith(status: 'read');
            }
            return m;
          }).toList();
          return s.copyWith(messages: updated);
        });
      }
    } else if (type == 'typing.started') {
      final convId = payload['conversation_id'] as String?;
      if (convId != null) {
        _updateConversationState(convId, (s) => s.copyWith(isTyping: true));
      }
    } else if (type == 'typing.stopped') {
      final convId = payload['conversation_id'] as String?;
      if (convId != null) {
        _updateConversationState(convId, (s) => s.copyWith(isTyping: false));
      }
    } else if (type == 'presence.online') {
      for (final convId in state.keys) {
        _updateConversationState(convId, (s) => s.copyWith(peerOnline: true));
      }
    } else if (type == 'presence.offline') {
      for (final convId in state.keys) {
        _updateConversationState(
          convId,
          (s) => s.copyWith(peerOnline: false, isTyping: false),
        );
      }
    } else if (type == 'presence.status') {
      final isOnline = payload['is_online'] as bool? ?? false;
      for (final convId in state.keys) {
        _updateConversationState(
          convId,
          (s) => s.copyWith(peerOnline: isOnline),
        );
      }
    }
  }

  // ── Helpers ───────────────────────────────────────────────────────────────────

  void _upsertMessage(
    String conversationId,
    MessageModel msg, {
    String? replaceClientId,
  }) {
    _updateConversationState(conversationId, (s) {
      final list = List<MessageModel>.from(s.messages);
      final idxById = list.indexWhere((m) => m.id == msg.id);
      final idxByClient = replaceClientId != null
          ? list.indexWhere((m) => m.clientMessageId == replaceClientId)
          : -1;

      if (idxById >= 0) {
        list[idxById] = msg;
      } else if (idxByClient >= 0) {
        list[idxByClient] = msg;
      } else {
        list.add(msg);
        list.sort((a, b) => a.sequence.compareTo(b.sequence));
      }
      return s.copyWith(messages: list);
    });
  }

  void _markRead(String conversationId) {
    final current = getConversationState(conversationId);
    if (current.messages.isEmpty) return;
    final maxSeq = current.messages.last.sequence;
    _repo.markRead(conversationId: conversationId, sequence: maxSeq).ignore();
  }

  void _markInboundDelivered(String conversationId, List<MessageModel> msgs) {
    for (final m in msgs) {
      if (m.status == 'sent') {
        _repo
            .markDelivered(conversationId: conversationId, messageId: m.id)
            .ignore();
      }
    }
  }

  String _dioError(DioException e, String fallback) {
    if (e.response?.data is Map && e.response?.data['detail'] != null) {
      return e.response?.data['detail'].toString() ?? fallback;
    }
    return fallback;
  }
}
