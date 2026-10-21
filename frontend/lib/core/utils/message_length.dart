import 'package:flutter/services.dart';

/// Maximum length of a message body.
///
/// Counting rule: one **Unicode code point** counts as one character
/// (identical to Python's `len()`, which the backend uses). An emoji
/// therefore counts as one character, and a message of 144 emoji is a valid
/// 144-character message.
///
/// The backend trims the body before storing it, so the effective length that
/// is validated is the length of the trimmed text.
const int kMaxMessageLength = 144;

/// From this character count on, the counter switches to its warning colour.
const int kMessageCounterWarningThreshold = 120;

/// Counts the characters of a message body exactly like the backend does.
///
/// The backend receives the trimmed body and validates it with Python's
/// `len()` (code points), so the client counts the trimmed text as well.
int countMessageCharacters(String text) {
  return text.trim().runes.length;
}

/// Input formatter that keeps a message body within the character limit.
///
/// Flutter's built-in `LengthLimitingTextInputFormatter` counts *grapheme
/// clusters* (a flag emoji made of several code points counts as one), which
/// does not match the backend rule. This formatter counts code points
/// instead, so the client can never produce a message the API rejects.
///
/// An edit that would exceed the limit is rejected as a whole (the previous
/// value is kept). Text is never silently truncated.
class MessageLengthLimitingFormatter extends TextInputFormatter {
  const MessageLengthLimitingFormatter({this.maxLength = kMaxMessageLength});

  final int maxLength;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.trim().runes.length <= maxLength) {
      return newValue;
    }
    return oldValue;
  }
}
