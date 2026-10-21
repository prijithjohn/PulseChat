import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/call/presentation/call_labels.dart';

void main() {
  group('call metadata separator', () {
    test('is a single Unicode middle dot (U+00B7)', () {
      expect(callMetadataSeparator.codeUnits, hasLength(1));
      expect(callMetadataSeparator.codeUnitAt(0), 0x00B7);
      // The mojibake form was two code points: U+00C2 followed by U+00B7.
      expect(callMetadataSeparator.contains('\u00C2'), isFalse);
    });
  });

  group('formatCallDuration', () {
    test('pads minutes and seconds to two digits', () {
      expect(formatCallDuration(const Duration(seconds: 5)), '00:05');
      expect(formatCallDuration(const Duration(seconds: 14)), '00:14');
      expect(
        formatCallDuration(const Duration(minutes: 1, seconds: 5)),
        '01:05',
      );
    });

    test('keeps the full minute count for long calls', () {
      expect(formatCallDuration(const Duration(minutes: 100)), '100:00');
    });
  });

  group('formatCallSubtitle', () {
    test('builds "Outgoing · Video · mm:ss"', () {
      expect(
        formatCallSubtitle(
          outgoing: true,
          isVideo: true,
          duration: const Duration(seconds: 14),
        ),
        'Outgoing \u00B7 Video \u00B7 00:14',
      );
    });

    test('builds "Incoming · Voice" without a duration', () {
      expect(
        formatCallSubtitle(outgoing: false, isVideo: false),
        'Incoming \u00B7 Voice',
      );
    });

    test('never emits the mojibake sequence', () {
      final label = formatCallSubtitle(
        outgoing: true,
        isVideo: false,
        duration: const Duration(seconds: 3),
      );
      expect(label, 'Outgoing \u00B7 Voice \u00B7 00:03');
      expect(label.contains('\u00C2'), isFalse);
    });
  });
}
