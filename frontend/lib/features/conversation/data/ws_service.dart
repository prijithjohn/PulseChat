import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

/// Lightweight WebSocket client for realtime signaling events.
///
/// Connects to `ws://<host>/ws?token=<jwt>` and exposes a broadcast
/// stream of parsed event maps. Reconnection is handled externally by
/// the provider that owns this service.
class WsService {
  final String _wsUrl;
  WebSocketChannel? _channel;
  final _controller = StreamController<Map<String, dynamic>>.broadcast();
  bool _disposed = false;

  WsService(String baseUrl, String token)
      : _wsUrl = _toWsUrl(baseUrl, token);

  static String _toWsUrl(String baseUrl, String token) {
    final wsBase = baseUrl
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');
    return '$wsBase/ws?token=${Uri.encodeComponent(token)}';
  }

  Stream<Map<String, dynamic>> get events => _controller.stream;

  /// Connect (or re-connect) to the WebSocket endpoint.
  Future<void> connect() async {
    if (_disposed) return;
    try {
      _channel?.sink.close();
      _channel = WebSocketChannel.connect(Uri.parse(_wsUrl));
      _channel!.stream.listen(
        (raw) {
          if (_disposed) return;
          try {
            final decoded = jsonDecode(raw as String) as Map<String, dynamic>;
            _controller.add(decoded);
          } catch (_) {}
        },
        onError: (err) => _controller.addError(err),
        onDone: () {
          // Channel closed — caller decides whether to reconnect.
        },
        cancelOnError: false,
      );
      // Kick off a ping to confirm connection
      _sendRaw({'type': 'ping', 'payload': {}});
    } catch (e) {
      _controller.addError(e);
    }
  }

  /// Send a JSON event to the backend WebSocket gateway.
  void send(String eventType, Map<String, dynamic> payload) {
    _sendRaw({'type': eventType, 'payload': payload});
  }

  void _sendRaw(Map<String, dynamic> data) {
    try {
      _channel?.sink.add(jsonEncode(data));
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    _channel?.sink.close();
    _controller.close();
  }
}
