import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/logging/error_logger.dart';

void main() {
  test('error reports stay inside the backend log schema bounds', () {
    final payload = ErrorLogger.buildPayload(
      'source' * 100,
      'message' * 1000,
      StackTrace.fromString('stack' * 3000),
    );

    expect(
      (payload['source'] as String).length,
      lessThanOrEqualTo(ErrorLogger.maxSourceLength),
    );
    expect(
      (payload['message'] as String).length,
      lessThanOrEqualTo(ErrorLogger.maxMessageLength),
    );
    expect(
      (payload['stack'] as String).length,
      lessThanOrEqualTo(ErrorLogger.maxStackLength),
    );
    expect(payload['level'], 'error');
  });

  test('truncation does not leave an unpaired surrogate', () {
    // Place a surrogate pair across the truncation boundary.
    final payload = ErrorLogger.buildPayload(
      'flutter',
      '${'a' * (ErrorLogger.maxMessageLength - 4)}😀tail',
      null,
    );
    final message = payload['message'] as String;

    expect(message.length, lessThanOrEqualTo(ErrorLogger.maxMessageLength));
    expect(
      message.codeUnits.any((unit) => unit >= 0xD800 && unit <= 0xDBFF),
      isFalse,
    );
  });
}
