import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:pulsechat/core/config/api_config.dart';

class ErrorLogger {
  ErrorLogger._();

  static final Dio _client = Dio(
    BaseOptions(
      baseUrl: ApiConfig.baseUrl,
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
    ),
  );

  static void setupGlobalHandlers() {
    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      log(
        'flutter',
        details.exception,
        details.stack ?? StackTrace.current,
      );
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      log('platform', error, stack);
      return true;
    };
  }

  static void log(String source, Object error, [StackTrace? stack]) {
    debugPrint('PulseChat [$source] $error');
    unawaited(_report(source, error, stack));
  }

  static Future<void> _report(
    String source,
    Object error,
    StackTrace? stack,
  ) async {
    try {
      await _client.post(
        '/api/v1/logs/frontend',
        data: <String, dynamic>{
          'level': 'error',
          'source': source,
          'message': error.toString(),
          'stack': stack?.toString(),
        },
      );
    } catch (_) {
      // Logging must never interrupt the user flow.
    }
  }
}
