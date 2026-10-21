import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:pulsechat/core/config/api_config.dart';

class ErrorLogger {
  ErrorLogger._();

  // These must stay in sync with FrontendLogEntry in
  // backend/app/api/v1/endpoints/logs.py. Sending a longer field would make
  // the backend reject the report with HTTP 422.
  static const int maxSourceLength = 100;
  static const int maxMessageLength = 1000;
  static const int maxStackLength = 4000;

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
      log('flutter', details.exception, details.stack ?? StackTrace.current);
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
        data: buildPayload(source, error, stack),
      );
    } catch (_) {
      // Logging must never interrupt the user flow.
    }
  }

  /// Build a payload that always fits the backend's bounded log schema.
  @visibleForTesting
  static Map<String, dynamic> buildPayload(
    String source,
    Object error,
    StackTrace? stack,
  ) {
    return <String, dynamic>{
      'level': 'error',
      'source': _truncate(source, maxSourceLength),
      'message': _truncate(error.toString(), maxMessageLength),
      'stack': stack == null
          ? null
          : _truncate(stack.toString(), maxStackLength),
    };
  }

  /// Truncate without splitting a UTF-16 surrogate pair.
  static String _truncate(String value, int maxLength) {
    if (value.length <= maxLength) return value;
    const suffix = '...';
    var end = maxLength - suffix.length;
    if (end > 0 && _isHighSurrogate(value.codeUnitAt(end - 1))) {
      end--;
    }
    return '${value.substring(0, end)}$suffix';
  }

  static bool _isHighSurrogate(int codeUnit) =>
      codeUnit >= 0xD800 && codeUnit <= 0xDBFF;
}
