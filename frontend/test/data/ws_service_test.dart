import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/conversation/data/ws_service.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  test('reconnects after a transient socket close', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final firstConnection = Completer<WebSocket>();
    final secondConnection = Completer<WebSocket>();
    var connectionCount = 0;
    final serverSubscription = server.transform(WebSocketTransformer()).listen((
      socket,
    ) {
      connectionCount++;
      if (connectionCount == 1) {
        firstConnection.complete(socket);
      } else if (connectionCount == 2) {
        secondConnection.complete(socket);
      }
    });
    var connectedCount = 0;
    final disconnected = Completer<Object?>();
    final secondConnected = Completer<void>();
    final service = WsService(
      'http://127.0.0.1:${server.port}',
      'test-token',
      reconnectBaseDelay: const Duration(milliseconds: 10),
      reconnectMaxDelay: const Duration(milliseconds: 20),
      onConnected: () {
        connectedCount++;
        if (connectedCount >= 2 && !secondConnected.isCompleted) {
          secondConnected.complete();
        }
      },
      onDisconnected: (error) {
        if (!disconnected.isCompleted) disconnected.complete(error);
      },
    );
    addTearDown(() async {
      service.dispose();
      await serverSubscription.cancel();
      await server.close(force: true);
    });

    await service.connect();
    final firstSocket = await firstConnection.future.timeout(
      const Duration(seconds: 2),
    );
    await firstSocket.close(3001, 'temporary restart');
    await disconnected.future.timeout(const Duration(seconds: 2));
    await secondConnection.future.timeout(const Duration(seconds: 2));
    await secondConnected.future.timeout(const Duration(seconds: 2));

    expect(connectedCount, 2);
  });

  test('stops retrying after the configured reconnect attempt bound', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final firstConnection = Completer<WebSocket>();
    final firstDisconnect = Completer<void>();
    final exhausted = Completer<void>();
    final serverSubscription = server.transform(WebSocketTransformer()).listen((
      socket,
    ) {
      if (!firstConnection.isCompleted) firstConnection.complete(socket);
    });
    var channelAttempts = 0;
    var exhaustedCount = 0;
    var disconnectedCount = 0;
    final service = WsService(
      'http://127.0.0.1:${server.port}',
      'test-token',
      reconnectBaseDelay: const Duration(milliseconds: 5),
      reconnectMaxDelay: const Duration(milliseconds: 10),
      maxReconnectAttempts: 2,
      channelFactory: (uri) {
        channelAttempts++;
        if (channelAttempts > 1) {
          throw const SocketException('simulated reconnect failure');
        }
        return WebSocketChannel.connect(uri);
      },
      onDisconnected: (_) {
        disconnectedCount++;
        if (!firstDisconnect.isCompleted) firstDisconnect.complete();
      },
      onReconnectExhausted: () {
        exhaustedCount++;
        if (!exhausted.isCompleted) exhausted.complete();
      },
    );
    addTearDown(() async {
      service.dispose();
      await serverSubscription.cancel();
      await server.close(force: true);
    });

    await service.connect();
    await firstConnection.future.timeout(const Duration(seconds: 2));
    final firstSocket = await firstConnection.future;
    await firstSocket.close(3001, 'temporary restart');
    await firstDisconnect.future.timeout(const Duration(seconds: 2));
    await exhausted.future.timeout(const Duration(seconds: 2));

    expect(channelAttempts, 3);
    expect(exhaustedCount, 1);
    expect(disconnectedCount, 3);
    expect(service.isConnected, isFalse);
  });

  test('uses a fresh token for every WebSocket connection', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <Uri>[];
    final sockets = <WebSocket>[];
    final firstReady = Completer<void>();
    final secondReady = Completer<void>();
    final serverSubscription = server.listen((request) async {
      requests.add(request.uri);
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      if (sockets.length == 1 && !firstReady.isCompleted) {
        firstReady.complete();
      }
      if (sockets.length == 2 && !secondReady.isCompleted) {
        secondReady.complete();
      }
    });
    final tokens = ['fresh-token-1', 'fresh-token-2'];
    var tokenCalls = 0;
    var connectedCount = 0;
    final secondConnected = Completer<void>();
    final service = WsService(
      'http://127.0.0.1:${server.port}',
      'expired-token',
      tokenProvider: () async {
        final index = tokenCalls++;
        return index < tokens.length ? tokens[index] : tokens.last;
      },
      reconnectBaseDelay: const Duration(milliseconds: 10),
      reconnectMaxDelay: const Duration(milliseconds: 20),
      onConnected: () {
        connectedCount++;
        if (connectedCount >= 2 && !secondConnected.isCompleted) {
          secondConnected.complete();
        }
      },
    );
    addTearDown(() async {
      service.dispose();
      await serverSubscription.cancel();
      await server.close(force: true);
    });

    await service.connect();
    await firstReady.future.timeout(const Duration(seconds: 2));
    expect(requests.single.queryParameters['token'], 'fresh-token-1');

    await sockets.first.close(3001, 'temporary restart');
    await secondReady.future.timeout(const Duration(seconds: 2));
    await secondConnected.future.timeout(const Duration(seconds: 2));

    expect(requests.length, 2);
    expect(requests[1].queryParameters['token'], 'fresh-token-2');
    expect(tokenCalls, 2);
  });

  test('reports authentication failure when no token is available', () async {
    var authFailureCount = 0;
    var channelAttempts = 0;
    final service = WsService(
      'http://127.0.0.1:9',
      'expired-token',
      tokenProvider: () async => null,
      maxReconnectAttempts: 0,
      channelFactory: (uri) {
        channelAttempts++;
        return WebSocketChannel.connect(uri);
      },
      onAuthenticationFailed: () => authFailureCount++,
    );
    addTearDown(service.dispose);

    await service.connect();

    expect(channelAttempts, 0);
    expect(authFailureCount, 1);
    expect(service.isConnected, isFalse);
  });
}
