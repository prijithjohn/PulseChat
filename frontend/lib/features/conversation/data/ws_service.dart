import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

/// Lightweight WebSocket client for realtime signaling events.
///
/// Connects to `ws://<host>/api/v1/ws?token=<jwt>` and exposes a broadcast
/// stream of parsed event maps. An optional [tokenProvider] is resolved before
/// every connect/reconnect so an expired access token is never reused.
/// Reconnection is handled externally by the provider that owns this service.
class WsService {
  final String _baseUrl;
  String _token;
  final Future<String?> Function()? tokenProvider;
  void Function()? onConnected;
  void Function(Object? error)? onDisconnected;
  void Function()? onAuthenticationFailed;
  void Function()? onReconnectExhausted;
  final Duration reconnectBaseDelay;
  final Duration reconnectMaxDelay;
  final int maxReconnectAttempts;
  final WebSocketChannel Function(Uri uri) _channelFactory;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _channelSubscription;
  final _controller = StreamController<Map<String, dynamic>>.broadcast();
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _connecting = false;
  bool _connected = false;
  bool _disposed = false;
  bool _authenticationRejected = false;
  bool _reconnectExhausted = false;

  WsService(
    String baseUrl,
    String token, {
    this.onConnected,
    this.onDisconnected,
    this.onAuthenticationFailed,
    this.onReconnectExhausted,
    this.reconnectBaseDelay = const Duration(milliseconds: 500),
    this.reconnectMaxDelay = const Duration(seconds: 30),
    this.maxReconnectAttempts = 5,
    this.tokenProvider,
    WebSocketChannel Function(Uri uri)? channelFactory,
  }) : _baseUrl = baseUrl,
       _token = token,
       _channelFactory = channelFactory ?? WebSocketChannel.connect;

  static String _toWsUrl(String baseUrl, String token) {
    final wsBase = baseUrl
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');
    return '$wsBase/api/v1/ws?token=${Uri.encodeComponent(token)}';
  }

  Stream<Map<String, dynamic>> get events => _controller.stream;
  bool get isConnected => _connected;

  /// Connect (or re-connect) to the WebSocket endpoint.
  Future<void> connect() async {
    if (_disposed || _authenticationRejected || _connecting || _connected) {
      return;
    }
    _connecting = true;
    WebSocketChannel? channel;
    try {
      final provider = tokenProvider;
      if (provider != null) {
        final token = await provider();
        if (_disposed) return;
        if (token == null || token.isEmpty) {
          _authenticationRejected = true;
          onAuthenticationFailed?.call();
          return;
        }
        _token = token;
      }
      channel = _channelFactory(Uri.parse(_toWsUrl(_baseUrl, _token)));
      _channel = channel;
      _channelSubscription = channel.stream.listen(
        (raw) {
          if (_disposed) return;
          try {
            final decoded = jsonDecode(raw as String) as Map<String, dynamic>;
            _controller.add(decoded);
          } catch (_) {}
        },
        onError: (Object error) => _handleConnectionLost(channel!, error),
        onDone: () => _handleConnectionLost(channel!, null),
        cancelOnError: false,
      );
      await channel.ready;
      if (_disposed || !identical(channel, _channel)) return;
      _connected = true;
      _reconnectAttempt = 0;
      _reconnectExhausted = false;
      _sendRaw({'type': 'ping', 'payload': {}});
      onConnected?.call();
    } catch (e) {
      if (channel != null) {
        _handleConnectionLost(channel, e);
      } else if (!_disposed) {
        onDisconnected?.call(e);
        _scheduleReconnect();
      }
    } finally {
      _connecting = false;
      if (!_disposed &&
          !_authenticationRejected &&
          !_connected &&
          _channel == null &&
          _reconnectTimer == null) {
        _scheduleReconnect();
      }
    }
  }

  void _handleConnectionLost(WebSocketChannel channel, Object? error) {
    if (_disposed || !identical(channel, _channel)) return;
    _channel = null;
    _connected = false;
    final subscription = _channelSubscription;
    _channelSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    if (error != null) _controller.addError(error);
    onDisconnected?.call(error);

    if (channel.closeCode == 4001 || channel.closeCode == 4003) {
      _authenticationRejected = true;
      onAuthenticationFailed?.call();
      return;
    }
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || _reconnectExhausted || _reconnectTimer != null) return;
    if (_reconnectAttempt >= maxReconnectAttempts) {
      _reconnectExhausted = true;
      onReconnectExhausted?.call();
      return;
    }
    var delay = reconnectBaseDelay;
    for (var attempt = 0; attempt < _reconnectAttempt; attempt++) {
      if (delay >= reconnectMaxDelay ~/ 2) {
        delay = reconnectMaxDelay;
        break;
      }
      delay *= 2;
    }
    if (delay > reconnectMaxDelay) delay = reconnectMaxDelay;
    _reconnectAttempt++;
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      unawaited(connect());
    });
  }

  /// Send a JSON event to the backend WebSocket gateway.
  void send(String eventType, Map<String, dynamic> payload) {
    _sendRaw({'type': eventType, 'payload': payload});
  }

  void _sendRaw(Map<String, dynamic> data) {
    if (!_connected) return;
    try {
      _channel?.sink.add(jsonEncode(data));
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final channel = _channel;
    _channel = null;
    _connected = false;
    final subscription = _channelSubscription;
    _channelSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    unawaited(channel?.sink.close());
    _controller.close();
  }
}
