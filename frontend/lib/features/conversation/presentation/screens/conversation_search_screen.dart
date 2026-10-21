import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../domain/models/message_model.dart';
import '../providers/conversation_provider.dart';
import '../providers/message_provider.dart';

/// Search the message history of a single conversation.
///
/// The backend scopes the query to this conversation and to the caller's
/// clear-chat watermark, so results never leak another thread or cleared
/// history. Tapping a result returns to the chat.
class ConversationSearchScreen extends ConsumerStatefulWidget {
  final String conversationId;

  const ConversationSearchScreen({super.key, required this.conversationId});

  @override
  ConsumerState<ConversationSearchScreen> createState() =>
      _ConversationSearchScreenState();
}

class _ConversationSearchScreenState
    extends ConsumerState<ConversationSearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  int _generation = 0;
  String _query = '';
  List<MessageModel> _results = const [];
  bool _hasMore = false;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    setState(() {
      _query = query;
      _error = null;
      if (query.isEmpty) {
        _results = const [];
        _hasMore = false;
        _loading = false;
      } else {
        _loading = true;
      }
    });
    if (query.isEmpty) {
      _generation++;
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      _runSearch(query);
    });
  }

  Future<void> _runSearch(String query) async {
    final generation = ++_generation;
    if (!_loading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final result = await ref
          .read(messageRepositoryProvider)
          .searchMessages(conversationId: widget.conversationId, query: query);
      if (!mounted || generation != _generation || query != _query) return;
      setState(() {
        _results = result.items;
        _hasMore = result.hasMore;
        _loading = false;
        _error = null;
      });
    } on DioException catch (e) {
      if (!mounted || generation != _generation || query != _query) return;
      final data = e.response?.data;
      final detail = data is Map && data['detail'] != null
          ? data['detail'].toString()
          : 'Search failed. Please try again.';
      setState(() {
        _loading = false;
        _error = detail;
      });
    } catch (_) {
      if (!mounted || generation != _generation || query != _query) return;
      setState(() {
        _loading = false;
        _error = 'Search failed. Please try again.';
      });
    }
  }

  void _clear() {
    _debounce?.cancel();
    _generation++;
    _controller.clear();
    setState(() {
      _query = '';
      _results = const [];
      _hasMore = false;
      _loading = false;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final conversations = ref.watch(conversationListProvider).conversations;
    final conv = conversations
        .where((c) => c.id == widget.conversationId)
        .firstOrNull;
    final me = ref.watch(authNotifierProvider).user?.id;
    final peerName = conv?.participant.name ?? 'Contact';

    return Scaffold(
      backgroundColor: AppTheme.surface,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        title: Text(
          'Search in chat',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: TextField(
              key: const Key('conversation-search-field'),
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: _onChanged,
              onSubmitted: (value) {
                _debounce?.cancel();
                final query = value.trim();
                if (query.isNotEmpty) _runSearch(query);
              },
              decoration: InputDecoration(
                hintText: 'Search this conversation',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        key: const Key('conversation-search-clear'),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: _clear,
                      ),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          Expanded(
            child: _buildBody(context, me: me, peerName: peerName),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required String? me,
    required String peerName,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    if (_query.isEmpty) {
      return _SearchNote(
        icon: Icons.manage_search_rounded,
        title: 'Search messages',
        message: 'Find a word or phrase in this conversation.',
      );
    }
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_error != null) {
      return _SearchNote(
        icon: Icons.error_outline_rounded,
        title: 'Search failed',
        message: _error!,
        onRetry: () => _runSearch(_query),
      );
    }
    if (_results.isEmpty) {
      return _SearchNote(
        icon: Icons.search_off_rounded,
        title: 'No messages found',
        message: 'No results for “$_query”. Try a different word.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Text(
            '${_results.length} ${_results.length == 1 ? 'message' : 'messages'}'
            '${_hasMore ? ' (latest matches)' : ''}',
            style: TextStyle(
              fontSize: 12,
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            itemCount: _results.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final message = _results[index];
              final isMine = message.senderId == me;
              return _SearchResultTile(
                key: Key('search-result-${message.id}'),
                message: message,
                query: _query,
                senderLabel: isMine ? 'You' : peerName,
                onTap: () =>
                    context.go('/conversations/${widget.conversationId}'),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SearchResultTile extends StatelessWidget {
  final MessageModel message;
  final String query;
  final String senderLabel;
  final VoidCallback onTap;

  const _SearchResultTile({
    super.key,
    required this.message,
    required this.query,
    required this.senderLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bodyStyle = TextStyle(
      fontSize: 14,
      height: 1.35,
      color: colorScheme.onSurface,
    );

    return Material(
      color: colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      senderLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.secondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _formatTimestamp(message.createdAt),
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(
                  children: _highlight(
                    message.body,
                    query,
                    bodyStyle,
                    bodyStyle.copyWith(
                      backgroundColor: colorScheme.secondary.withValues(
                        alpha: 0.18,
                      ),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  static List<TextSpan> _highlight(
    String text,
    String query,
    TextStyle base,
    TextStyle match,
  ) {
    if (query.isEmpty) return [TextSpan(text: text, style: base)];
    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final index = lowerText.indexOf(lowerQuery, start);
      if (index < 0) break;
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index), style: base));
      }
      final end = index + query.length;
      if (end > text.length) break;
      spans.add(TextSpan(text: text.substring(index, end), style: match));
      start = end;
    }
    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start), style: base));
    }
    return spans;
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final diff = today.difference(day).inDays;
    final h24 = local.hour;
    final hour = h24 % 12 == 0 ? 12 : h24 % 12;
    final ampm = h24 >= 12 ? 'PM' : 'AM';
    final minute = local.minute.toString().padLeft(2, '0');
    if (diff == 0) return '$hour:$minute $ampm';
    if (diff == 1) return 'Yesterday';
    return '${local.day} ${_months[local.month - 1]}';
  }
}

class _SearchNote extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onRetry;

  const _SearchNote({
    required this.icon,
    required this.title,
    required this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: colorScheme.outline),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ],
        ),
      ),
    );
  }
}
