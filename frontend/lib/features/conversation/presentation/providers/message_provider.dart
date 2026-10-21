import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/lifecycle/app_lifecycle_provider.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/presence/presence_provider.dart';
import '../../../../core/storage/token_storage.dart';
import '../../../../core/utils/message_length.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/message_repository.dart';
import '../../data/ws_service.dart';
import '../../domain/models/message_model.dart';
import 'conversation_provider.dart';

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

  const MessageListState({
    this.messages = const [],
    this.isLoading = false,
    this.hasMore = false,
    this.errorMessage,
    this.sendStatus = MessageSendStatus.idle,
    this.sendError,
    this.isTyping = false,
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
  }) {
    return MessageListState(
      messages: messages ?? this.messages,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      sendStatus: sendStatus ?? this.sendStatus,
      sendError: clearSendError ? null : (sendError ?? this.sendError),
      isTyping: isTyping ?? this.isTyping,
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
  MessageNotifier() : _repositoryOverride = null, _wsOverride = null;

  MessageNotifier.forTesting({
    required MessageRepository repository,
    required WsService ws,
  }) : _repositoryOverride = repository,
       _wsOverride = ws;

  final MessageRepository? _repositoryOverride;
  final WsService? _wsOverride;
  late MessageRepository _repo;
  WsService? _ws;
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  final _uuid = const Uuid();
  final Map<String, int> _oldestSequence = {};
  final Map<String, int> _latestSequence = {};
  final Set<String> _activeConversations = {};
  final Set<String> _loadedConversations = {};
  final Set<String> _clearingConversations = {};
  Future<void>? _connectingWs;
  int _wsGeneration = 0;
  bool _wsConnected = false;

  @override
  Map<String, MessageListState> build() {
    _repo = _repositoryOverride ?? ref.watch(messageRepositoryProvider);
    ref.onDispose(() {
      _wsGeneration++;
      _wsSub?.cancel();
      _ws?.dispose();
      _ws = null;
    });

    if (_wsOverride != null) {
      _attachWebSocket(_wsOverride);
      unawaited(_wsOverride.connect());
    } else {
      ref.listen(authNotifierProvider, (previous, next) {
        if (next.isAuthenticated) {
          _connectWs();
        } else {
          _disconnectWs();
        }
      });
      if (ref.read(authNotifierProvider).isAuthenticated) _connectWs();
    }
    ref.listen(appLifecycleProvider, (previous, next) {
      if (next == AppLifecyclePhase.paused ||
          next == AppLifecyclePhase.hidden) {
        // Closing the socket while the app is not in the foreground lets the
        // server broadcast presence.offline right away instead of leaving the
        // user looking "online" after they swiped the app away.
        if (_ws != null) _disconnectWs(clearMessages: false);
      } else if (next == AppLifecyclePhase.resumed &&
          previous != AppLifecyclePhase.resumed &&
          _ws == null &&
          _wsOverride == null &&
          ref.read(authNotifierProvider).isAuthenticated) {
        unawaited(_connectWs());
      }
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
    _activeConversations.add(conversationId);
    if (!_loadedConversations.contains(conversationId)) {
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(isLoading: true),
      );
      await loadMessages(conversationId);
    } else {
      await _syncMissedMessages(conversationId);
    }
    await _restorePendingOutgoingMessages(conversationId);
  }

  void leaveConversation(String conversationId) {
    _activeConversations.remove(conversationId);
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
      await _repo.cacheMessages(
        conversationId: conversationId,
        messages: result.items,
      );
      _loadedConversations.add(conversationId);
      for (final message in result.items) {
        _upsertMessage(conversationId, message);
      }
      final lastSequence = result.lastSequence;
      if (lastSequence != null) {
        _latestSequence.update(
          conversationId,
          (current) => current > lastSequence ? current : lastSequence,
          ifAbsent: () => lastSequence,
        );
        if (_wsConnected &&
            (_latestSequence[conversationId] ?? lastSequence) > lastSequence) {
          unawaited(
            _syncMissedMessages(conversationId, afterSequence: lastSequence),
          );
        }
      }
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(hasMore: result.hasMore, isLoading: false),
      );
      _markInboundDelivered(conversationId, result.items);
      if (_activeConversations.contains(conversationId)) {
        _markRead(conversationId);
      }
    } on DioException catch (e) {
      final cached = await _repo.loadCachedMessages(conversationId);
      if (cached.isNotEmpty) {
        for (final message in cached) {
          _upsertMessage(conversationId, message);
        }
        _loadedConversations.add(conversationId);
        _updateConversationState(
          conversationId,
          (s) => s.copyWith(
            isLoading: false,
            errorMessage: 'Showing cached messages while offline.',
          ),
        );
        return;
      }
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(
          isLoading: false,
          errorMessage: _dioError(e, 'Failed to load messages.'),
        ),
      );
    } catch (_) {
      final cached = await _repo.loadCachedMessages(conversationId);
      if (cached.isNotEmpty) {
        for (final message in cached) {
          _upsertMessage(conversationId, message);
        }
        _loadedConversations.add(conversationId);
        _updateConversationState(
          conversationId,
          (s) => s.copyWith(
            isLoading: false,
            errorMessage: 'Showing cached messages while offline.',
          ),
        );
        return;
      }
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
    // The limit counts Unicode code points, exactly like the backend.
    if (body.trim().isEmpty ||
        countMessageCharacters(body) > kMaxMessageLength) {
      return;
    }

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
      await _repo.removePendingOutgoingMessage(clientId);
      _upsertMessage(conversationId, sent, replaceClientId: clientId);
      ref
          .read(conversationListProvider.notifier)
          .applyMessageToSummary(
            conversationId: conversationId,
            messageId: sent.id,
            senderId: sent.senderId,
            currentUserId: currentUserId,
            body: sent.body,
            status: sent.status,
            createdAt: sent.createdAt,
            isDeleted: sent.isDeleted,
            isConversationActive: true,
          );
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(sendStatus: MessageSendStatus.idle),
      );
    } on DioException catch (e) {
      if (_isPermanentSendFailure(e)) {
        _updateConversationState(
          conversationId,
          (s) => s.copyWith(
            messages: s.messages
                .map(
                  (m) => m.clientMessageId == clientId
                      ? m.copyWith(status: 'failed')
                      : m,
                )
                .toList(),
            sendStatus: MessageSendStatus.error,
            sendError: _dioError(e, 'Message could not be sent.'),
          ),
        );
        return;
      }
      await _repo.enqueueOutgoingMessage(
        conversationId: conversationId,
        clientMessageId: clientId,
        body: body.trim(),
        currentUserId: currentUserId,
      );
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(
          messages: s.messages
              .map(
                (m) => m.clientMessageId == clientId
                    ? m.copyWith(status: 'queued')
                    : m,
              )
              .toList(),
          sendStatus: MessageSendStatus.error,
          sendError: 'Offline. Message queued for retry.',
        ),
      );
    } catch (_) {
      await _repo.enqueueOutgoingMessage(
        conversationId: conversationId,
        clientMessageId: clientId,
        body: body.trim(),
        currentUserId: currentUserId,
      );
      _updateConversationState(
        conversationId,
        (s) => s.copyWith(
          messages: s.messages
              .map(
                (m) => m.clientMessageId == clientId
                    ? m.copyWith(status: 'queued')
                    : m,
              )
              .toList(),
          sendStatus: MessageSendStatus.error,
          sendError: 'Unexpected error. Please retry.',
        ),
      );
    }
  }

  Future<void> deleteMessage(String conversationId, String messageId) async {
    await _repo.deleteMessage(
      conversationId: conversationId,
      messageId: messageId,
    );
    final current = state[conversationId] ?? const MessageListState();
    final updated = current.messages
        .map(
          (message) => message.id == messageId
              ? message.copyWith(
                  isDeleted: true,
                  body: '[This message was deleted]',
                  deletedAt: DateTime.now(),
                )
              : message,
        )
        .toList();
    _updateConversationState(
      conversationId,
      (current) => current.copyWith(messages: updated),
    );
    await _repo.cacheMessages(
      conversationId: conversationId,
      messages: updated.where((m) => m.id == messageId).toList(),
    );
  }

  void clearSendError(String conversationId) {
    _updateConversationState(
      conversationId,
      (s) =>
          s.copyWith(clearSendError: true, sendStatus: MessageSendStatus.idle),
    );
  }

  /// Clear this user's copy of a chat ("Clear chat").
  ///
  /// The server records a per-participant watermark (the peer's copy is
  /// untouched), local cached rows and the queued outbox for the conversation
  /// are removed, and the in-memory thread plus inbox preview are reset.
  ///
  /// Returns `null` on success or a user-facing error message. A second tap
  /// while the request is in flight is ignored, so only one clear is sent.
  Future<String?> clearChat(String conversationId) async {
    if (_clearingConversations.contains(conversationId)) return null;
    _clearingConversations.add(conversationId);
    try {
      await _repo.clearChat(conversationId: conversationId);
      await _repo.deleteCachedMessages(conversationId);
      await _repo.deletePendingOutgoingMessages(conversationId);

      // Keep the highest sequence seen so an online catch-up after this clear
      // only asks for messages created after it. The server watermark is the
      // real authority and also hides anything the client had not loaded yet.
      final latest = _latestSequence[conversationId];
      if (latest != null) _oldestSequence[conversationId] = latest;
      _loadedConversations.add(conversationId);

      _updateConversationState(
        conversationId,
        (s) => s.copyWith(
          messages: const [],
          hasMore: false,
          isLoading: false,
          clearError: true,
          isTyping: false,
        ),
      );
      ref
          .read(conversationListProvider.notifier)
          .clearConversationPreview(conversationId);
      return null;
    } on DioException catch (e) {
      return _dioError(e, 'Could not clear this chat.');
    } catch (_) {
      return 'Could not clear this chat.';
    } finally {
      _clearingConversations.remove(conversationId);
    }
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
    if (_ws != null) return;
    final pending = _connectingWs;
    if (pending != null) return pending;
    final generation = ++_wsGeneration;
    final connection = _startWs(generation);
    _connectingWs = connection;
    try {
      await connection;
      if (_wsConnected) {
        await _flushPendingOutgoingMessages();
      }
    } finally {
      if (identical(_connectingWs, connection)) _connectingWs = null;
    }
  }

  Future<void> _startWs(int generation) async {
    try {
      final token = await TokenStorage().getAccessToken();
      if (token == null || token.isEmpty || generation != _wsGeneration) return;
      final baseUrl = ApiClient.instance.options.baseUrl;
      final service = WsService(
        baseUrl,
        token,
        tokenProvider: _getValidWsToken,
        onConnected: _onWebSocketConnected,
        onDisconnected: (_) => _wsConnected = false,
        onAuthenticationFailed: _handleWebSocketAuthenticationFailure,
      );
      if (generation != _wsGeneration) {
        service.dispose();
        return;
      }
      _attachWebSocket(service);
      await service.connect();
    } catch (_) {
      // REST history remains available while the socket retries or is unavailable.
    }
  }

  Future<String?> _getValidWsToken() async {
    if (!ref.mounted) return null;
    return ref.read(authRepositoryProvider).getValidAccessToken();
  }

  void _attachWebSocket(WsService service) {
    _ws = service;
    service.onConnected = _onWebSocketConnected;
    service.onDisconnected = (_) => _wsConnected = false;
    service.onAuthenticationFailed = _handleWebSocketAuthenticationFailure;
    _wsSub = service.events.listen(_onWsEvent, onError: (_) {});
  }

  void _disconnectWs({bool clearMessages = true}) {
    _wsGeneration++;
    _wsSub?.cancel();
    _wsSub = null;
    _ws?.dispose();
    _ws = null;
    _connectingWs = null;
    _wsConnected = false;
    if (clearMessages) {
      _activeConversations.clear();
      _loadedConversations.clear();
      _latestSequence.clear();
      _oldestSequence.clear();
      state = const {};
    }
  }

  void _onWebSocketConnected() {
    _wsConnected = true;
    unawaited(_recoverMissedMessages());
    unawaited(_flushPendingOutgoingMessages());
  }

  Future<void> _handleWebSocketAuthenticationFailure() async {
    await ref.read(authNotifierProvider.notifier).checkAuthStatus();
    if (!ref.mounted) return;
    if (ref.read(authNotifierProvider).isAuthenticated) {
      _disconnectWs(clearMessages: false);
      await _connectWs();
    }
  }

  Future<void> _recoverMissedMessages() async {
    for (final conversationId in _activeConversations.toList()) {
      await _syncMissedMessages(conversationId);
    }
  }

  Future<void> _flushPendingOutgoingMessages() async {
    if (!_wsConnected) return;

    final queued = await _repo.getPendingOutgoingMessages();
    for (final item in queued) {
      if (!_wsConnected) return;
      if (ref.read(authNotifierProvider).user?.id != item.currentUserId) {
        continue;
      }
      try {
        final sent = await _repo.sendMessage(
          conversationId: item.conversationId,
          clientMessageId: item.clientMessageId,
          body: item.body,
        );
        _upsertMessage(
          item.conversationId,
          sent,
          replaceClientId: item.clientMessageId,
        );
        await _repo.removePendingOutgoingMessage(item.clientMessageId);
      } on DioException catch (e) {
        if (!_isPermanentSendFailure(e)) return;
        await _repo.removePendingOutgoingMessage(item.clientMessageId);
        _updateConversationState(item.conversationId, (s) {
          final messages = s.messages
              .map(
                (message) => message.clientMessageId == item.clientMessageId
                    ? message.copyWith(status: 'failed')
                    : message,
              )
              .toList();
          return s.copyWith(
            messages: messages,
            sendStatus: MessageSendStatus.error,
            sendError: _dioError(e, 'Message could not be sent.'),
          );
        });
      } catch (_) {
        return;
      }
    }
  }

  Future<void> _restorePendingOutgoingMessages(String conversationId) async {
    final userId = ref.read(authNotifierProvider).user?.id;
    if (userId == null) return;

    try {
      final queued = await _repo.getPendingOutgoingMessages();
      if (!ref.mounted || ref.read(authNotifierProvider).user?.id != userId) {
        return;
      }
      for (final item in queued) {
        if (item.conversationId != conversationId ||
            item.currentUserId != userId ||
            getConversationState(conversationId).messages.any(
              (message) => message.clientMessageId == item.clientMessageId,
            )) {
          continue;
        }
        final messages = getConversationState(conversationId).messages;
        final nextSequence = messages.isEmpty ? 1 : messages.last.sequence + 1;
        _upsertMessage(
          conversationId,
          MessageModel(
            id: 'optimistic-${item.clientMessageId}',
            conversationId: item.conversationId,
            senderId: item.currentUserId,
            clientMessageId: item.clientMessageId,
            sequence: nextSequence,
            body: item.body,
            status: 'queued',
            createdAt: item.createdAt,
          ),
        );
      }
    } catch (_) {
      // Keep server history usable if the local outbox cannot be read.
    }
  }

  Future<void> _syncMissedMessages(
    String conversationId, {
    int? afterSequence,
  }) async {
    final lastSequence = afterSequence ?? _latestSequence[conversationId];
    if (!_wsConnected || lastSequence == null) return;
    var cursorSequence = lastSequence;

    try {
      while (_wsConnected) {
        final result = await _repo.listMessages(
          conversationId: conversationId,
          limit: 100,
          afterSequence: cursorSequence,
        );
        if (result.items.isEmpty) return;
        for (final message in result.items) {
          _upsertMessage(conversationId, message);
        }
        final nextSequence = result.items.last.sequence;
        if (nextSequence <= cursorSequence || result.items.length < 100) return;
        cursorSequence = nextSequence;
      }
    } catch (_) {
      // A later reconnect or conversation entry retries the sequence catch-up.
    }
  }

  void _onWsEvent(Map<String, dynamic> event) {
    final type = event['type'] as String? ?? '';
    final payload = event['payload'] as Map<String, dynamic>? ?? {};

    if (type == 'message.created') {
      final msg = MessageModel.fromJson(payload);
      final lastSequence = _latestSequence[msg.conversationId];
      if (lastSequence != null && msg.sequence > lastSequence + 1) {
        unawaited(
          _syncMissedMessages(msg.conversationId, afterSequence: lastSequence),
        );
      }
      _upsertMessage(msg.conversationId, msg);
      final currentUserId = ref.read(authNotifierProvider).user?.id;
      final isActive = _activeConversations.contains(msg.conversationId);
      if (msg.senderId != currentUserId) {
        _repo
            .markDelivered(
              conversationId: msg.conversationId,
              messageId: msg.id,
            )
            .ignore();
        if (isActive) {
          _markRead(msg.conversationId);
        }
      }
      final alreadyListed = ref
          .read(conversationListProvider)
          .conversations
          .any((c) => c.id == msg.conversationId);
      if (alreadyListed) {
        ref
            .read(conversationListProvider.notifier)
            .applyMessageToSummary(
              conversationId: msg.conversationId,
              messageId: msg.id,
              senderId: msg.senderId,
              currentUserId: currentUserId ?? '',
              body: msg.body,
              status: msg.status,
              createdAt: msg.createdAt,
              isDeleted: msg.isDeleted,
              isConversationActive: isActive,
            );
      } else {
        // The peer started this conversation while we were online. The local
        // row does not exist yet, so update-by-id is a no-op and the thread
        // would stay invisible until the next manual refresh. Fetch the list
        // once and admit the conversation with a server-authoritative row
        // (correct unread count and preview, including this message).
        unawaited(_admitUnknownConversation(msg.conversationId));
      }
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
            if (m.senderId == ref.read(authNotifierProvider).user?.id &&
                m.sequence <= lastReadSeq &&
                m.status != 'read') {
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
      final userId = payload['user_id'] as String?;
      if (userId != null) {
        ref.read(presenceProvider.notifier).set(userId, PresenceStatus.online);
      }
    } else if (type == 'presence.offline') {
      final userId = payload['user_id'] as String?;
      if (userId != null) {
        ref.read(presenceProvider.notifier).set(userId, PresenceStatus.offline);
      }
      for (final convId in state.keys) {
        _updateConversationState(convId, (s) => s.copyWith(isTyping: false));
      }
    } else if (type == 'presence.status') {
      final userId = payload['user_id'] as String?;
      if (userId != null) {
        final inCall = payload['in_call'] as bool? ?? false;
        final isOnline = payload['is_online'] as bool? ?? false;
        ref
            .read(presenceProvider.notifier)
            .set(
              userId,
              inCall
                  ? PresenceStatus.inCall
                  : (isOnline ? PresenceStatus.online : PresenceStatus.offline),
            );
      }
    }
  }

  // ── Helpers ───────────────────────────────────────────────────────────────────

  /// Fetches fresh summaries and inserts [conversationId] if the server knows
  /// a conversation the client has not seen yet (peer-initiated thread).
  Future<void> _admitUnknownConversation(String conversationId) async {
    try {
      final repo = ref.read(conversationRepositoryProvider);
      final summaries = await repo.listConversations();
      if (!ref.mounted) return;
      for (final summary in summaries) {
        if (summary.id != conversationId) continue;
        ref.read(conversationListProvider.notifier).upsertSummary(summary);
        return;
      }
    } catch (_) {
      // The next manual pull-to-refresh or app restart shows the thread.
    }
  }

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
      }
      list.removeWhere(
        (item) =>
            item.clientMessageId == msg.clientMessageId && item.id != msg.id,
      );
      list.sort((a, b) => a.sequence.compareTo(b.sequence));
      if (!msg.id.startsWith('optimistic-')) {
        _latestSequence.update(
          conversationId,
          (current) => current > msg.sequence ? current : msg.sequence,
          ifAbsent: () => msg.sequence,
        );
      }
      return s.copyWith(messages: list);
    });
  }

  void _markRead(String conversationId) {
    if (!_activeConversations.contains(conversationId)) return;
    final current = getConversationState(conversationId);
    if (current.messages.isEmpty) return;
    final maxSeq = current.messages.last.sequence;
    _repo.markRead(conversationId: conversationId, sequence: maxSeq).ignore();
  }

  void _markInboundDelivered(String conversationId, List<MessageModel> msgs) {
    final currentUserId = ref.read(authNotifierProvider).user?.id;
    for (final m in msgs) {
      if (m.status == 'sent' && m.senderId != currentUserId) {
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

  bool _isPermanentSendFailure(DioException error) {
    final statusCode = error.response?.statusCode;
    return statusCode != null &&
        statusCode >= 400 &&
        statusCode < 500 &&
        statusCode != 408 &&
        statusCode != 429;
  }
}
