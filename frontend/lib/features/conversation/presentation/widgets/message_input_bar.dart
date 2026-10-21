import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/message_length.dart';

/// Chat composer with a live character counter.
///
/// The counter shows the number of characters that the backend will validate
/// (Unicode code points of the trimmed body) out of [kMaxMessageLength].
/// The input formatter rejects input that would exceed the limit, so the
/// client can never produce a message the API rejects.
class MessageInputBar extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isSending;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend;

  const MessageInputBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.isSending,
    required this.onChanged,
    required this.onSend,
  });

  @override
  State<MessageInputBar> createState() => _MessageInputBarState();
}

class _MessageInputBarState extends State<MessageInputBar> {
  int _charCount = 0;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleTextChanged);
    _handleTextChanged();
  }

  void _handleTextChanged() {
    final count = countMessageCharacters(widget.controller.text);
    final hasText = widget.controller.text.trim().isNotEmpty;
    if (count == _charCount && hasText == _hasText) return;
    setState(() {
      _charCount = count;
      _hasText = hasText;
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleTextChanged);
    super.dispose();
  }

  /// Width reserved for the counter.
  ///
  /// The counter must never wrap (wrapping pushes it out of alignment and
  /// grows the composer) and must not make the input jump while the count
  /// grows. The widest label the counter can display is `145/144` — the
  /// over-limit state is only reachable through an out-of-band value. The
  /// label is measured with the effective text style and the current text
  /// scale, so the slot is correct for every font and accessibility setting.
  double _counterSlotWidth(BuildContext context, TextStyle style) {
    final effectiveStyle = DefaultTextStyle.of(context).style
        .merge(style.copyWith(fontWeight: FontWeight.w700));
    final painter = TextPainter(
      text: TextSpan(
        text: '${kMaxMessageLength + 1}/$kMaxMessageLength',
        style: effectiveStyle,
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    return painter.width.ceilToDouble() + 2;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    final isOverLimit = _charCount > kMaxMessageLength;
    final atLimit = _charCount == kMaxMessageLength;
    final inWarningRange = _charCount >= kMessageCounterWarningThreshold;
    final canSend = _hasText && !isOverLimit;

    // Keep secondary copy readable but visibly quieter than the message text.
    // The dark scheme needs a little more muting because its onSurfaceVariant
    // is significantly brighter than the light one. Both values keep at least
    // 4.5:1 contrast against the field surface.
    final mutedTextColor = colorScheme.onSurfaceVariant.withValues(
      alpha: isDark ? 0.70 : 0.80,
    );

    // Colours: neutral below 120, warning for 120–143, error from 144 on.
    // Exactly 144 is still sendable; only a value above it disables sending.
    final counterColor = isOverLimit || atLimit
        ? colorScheme.error
        : inWarningRange
        ? AppTheme.warning
        : mutedTextColor;
    final counterStyle = TextStyle(
      fontSize: 11,
      color: counterColor,
      fontWeight: isOverLimit || atLimit ? FontWeight.w700 : FontWeight.w600,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // The counter is useful at normal widths but must not push the field
        // out of the row when the window is very narrow. The send control also
        // gets a compact size so the composer never overflows during a resize.
        final showCounter = constraints.maxWidth >= 180;
        final compact = constraints.maxWidth < 120;
        final horizontalPadding = compact ? 4.0 : 8.0;
        final sendSize = compact ? 36.0 : 40.0;
        final counterSlotWidth = showCounter
            ? _counterSlotWidth(context, counterStyle)
            : 0.0;

        return Container(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            4,
            horizontalPadding,
            4,
          ),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            border: Border(
              top: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.35),
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Compact single field: the counter lives in the trailing corner of
              // the same bubble, so the bar stays one horizontal row.
              Expanded(
                child: Container(
                  key: const Key('message-input-container'),
                  constraints: BoxConstraints(
                    minHeight: sendSize,
                    maxHeight: 132,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(20),
                    border: isOverLimit
                        ? Border.all(color: colorScheme.error)
                        : null,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: CallbackShortcuts(
                          bindings: {
                            SingleActivator(
                              LogicalKeyboardKey.enter,
                              shift: false,
                              control: false,
                              alt: false,
                              meta: false,
                            ): widget.onSend,
                          },
                          child: TextField(
                            key: Key('message-input-field'),
                            controller: widget.controller,
                            focusNode: widget.focusNode,
                            minLines: 1,
                            maxLines: 5,
                            keyboardType: TextInputType.multiline,
                            textAlignVertical: TextAlignVertical.center,
                            inputFormatters: const [
                              MessageLengthLimitingFormatter(),
                            ],
                            style: TextStyle(
                              color: colorScheme.onSurface,
                              fontSize: 15,
                              height: 1.35,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Message',
                              hintStyle: TextStyle(
                                color: mutedTextColor,
                                fontSize: 15,
                              ),
                              contentPadding: const EdgeInsets.fromLTRB(
                                14,
                                10,
                                8,
                                10,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              errorBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              filled: false,
                              isDense: true,
                            ),
                            onChanged: widget.onChanged,
                            textInputAction: TextInputAction.newline,
                          ),
                        ),
                      ),
                      // Live character counter in the trailing corner of the field
                      if (showCounter)
                        Padding(
                          padding: const EdgeInsets.only(right: 12, bottom: 10),
                          child: SizedBox(
                            width: counterSlotWidth,
                            child: Text(
                              '$_charCount/$kMaxMessageLength',
                              key: Key('message-counter'),
                              maxLines: 1,
                              softWrap: false,
                              textAlign: TextAlign.right,
                              style: counterStyle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: compact ? 4 : 8),
              // Send button: the same height as the empty field keeps it
              // vertically aligned; it stays on the baseline as the field grows.
              SizedBox(
                key: const Key('message-send-button'),
                width: sendSize,
                height: sendSize,
                child: Material(
                  color: canSend
                      ? colorScheme.secondary
                      : colorScheme.surfaceContainerHighest,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: (!canSend || widget.isSending)
                        ? null
                        : widget.onSend,
                    child: Center(
                      child: widget.isSending
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              Icons.send_rounded,
                              size: 20,
                              color: canSend
                                  ? colorScheme.onSecondary
                                  : colorScheme.onSurfaceVariant,
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
