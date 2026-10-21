import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/theme/app_theme.dart';
import 'package:pulsechat/core/utils/message_length.dart';
import 'package:pulsechat/features/conversation/presentation/widgets/message_input_bar.dart';

void main() {
  late TextEditingController controller;
  late FocusNode focusNode;

  setUp(() {
    controller = TextEditingController();
    focusNode = FocusNode();
  });

  tearDown(() {
    controller.dispose();
    focusNode.dispose();
  });

  Future<void> pumpComposer(
    WidgetTester tester, {
    ThemeData? theme,
    VoidCallback? onSend,
    ValueChanged<String>? onChanged,
    TextScaler textScaler = TextScaler.noScaling,
    Size? surfaceSize,
  }) async {
    if (surfaceSize != null) {
      tester.view.physicalSize = surfaceSize;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    final effectiveTheme = theme ?? AppTheme.lightTheme;
    // The composer reads the shared AppTheme warning token, which resolves
    // against the theme bound by the app root in production.
    AppTheme.bindTheme(effectiveTheme);
    await tester.pumpWidget(
      MaterialApp(
        theme: effectiveTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: Scaffold(
          body: MessageInputBar(
            controller: controller,
            focusNode: focusNode,
            isSending: false,
            onChanged: onChanged ?? (_) {},
            onSend: onSend ?? () {},
          ),
        ),
      ),
    );
    // MaterialApp animates theme changes; let the new colour scheme settle
    // before tests read theme-derived composer colours.
    await tester.pumpAndSettle();
  }

  String counterText(WidgetTester tester) {
    return tester.widget<Text>(find.byKey(const Key('message-counter'))).data!;
  }

  Color counterColor(WidgetTester tester) {
    return tester
        .widget<Text>(find.byKey(const Key('message-counter')))
        .style!
        .color!;
  }

  Finder inputField() => find.byKey(const Key('message-input-field'));

  Color hintColor(WidgetTester tester) {
    final field = tester.widget<TextField>(inputField());
    return field.decoration!.hintStyle!.color!;
  }

  void expectMutedSecondary(Color color, ThemeData theme) {
    expect(color.a, lessThan(1.0));
    expect(color.withValues(alpha: 1.0), theme.colorScheme.onSurfaceVariant);
    final background = theme.colorScheme.surfaceContainerHigh;
    final composited = Color.alphaBlend(color, background);
    expect(_contrastRatio(composited, background), greaterThanOrEqualTo(4.5));
  }

  group('Character counting rule', () {
    test('counts Unicode code points, matching the backend', () {
      expect(countMessageCharacters(''), 0);
      expect(countMessageCharacters('a'), 1);
      expect(countMessageCharacters('hello'), 5);
      expect(countMessageCharacters('😀'), 1);
      expect(countMessageCharacters('😀😀'), 2);
      // A combining sequence is two code points (the backend counts them the
      // same way).
      expect(countMessageCharacters('e\u0301'), 2);
      // The backend validates the trimmed body.
      expect(countMessageCharacters('  hello  '), 5);
    });

    test('the formatter rejects input beyond the limit without truncating', () {
      const formatter = MessageLengthLimitingFormatter();
      final oldValue = TextEditingValue(text: List.filled(144, 'a').join());
      final result = formatter.formatEditUpdate(
        oldValue,
        TextEditingValue(text: List.filled(145, 'a').join()),
      );
      expect(result.text.length, 144);
    });

    test('the formatter accepts input at the limit', () {
      const formatter = MessageLengthLimitingFormatter();
      final result = formatter.formatEditUpdate(
        const TextEditingValue(),
        TextEditingValue(text: List.filled(144, 'a').join()),
      );
      expect(result.text.length, 144);
    });

    test('the formatter measures the trimmed body like the backend', () {
      const formatter = MessageLengthLimitingFormatter();
      final body = List.filled(144, 'a').join();
      final padded = '   $body   ';
      final result = formatter.formatEditUpdate(
        const TextEditingValue(),
        TextEditingValue(text: padded),
      );
      expect(result.text, padded);
      expect(countMessageCharacters(result.text), 144);
    });
  });

  group('Composer counter', () {
    testWidgets('shows 0/144 for an empty composer', (tester) async {
      await pumpComposer(tester);
      expect(counterText(tester), '0/144');
    });

    testWidgets('updates while typing', (tester) async {
      await pumpComposer(tester);

      await tester.enterText(find.byKey(const Key('message-input-field')), 'a');
      await tester.pump();
      expect(counterText(tester), '1/144');

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'ab',
      );
      await tester.pump();
      expect(counterText(tester), '2/144');

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'a' * 100,
      );
      await tester.pump();
      expect(counterText(tester), '100/144');
    });

    testWidgets('shows 144/144 at the limit', (tester) async {
      await pumpComposer(tester);

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'a' * 144,
      );
      await tester.pump();
      expect(counterText(tester), '144/144');
    });

    testWidgets('blocks a 145 character attempt', (tester) async {
      await pumpComposer(tester);

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'a' * 145,
      );
      await tester.pump();

      // The formatter rejects the edit as a whole: nothing is inserted and
      // nothing is silently truncated.
      expect(controller.text, isEmpty);
      expect(counterText(tester), '0/144');
    });

    testWidgets('keeps the existing text when the limit is exceeded', (
      tester,
    ) async {
      await pumpComposer(tester);

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'a' * 144,
      );
      await tester.pump();
      expect(counterText(tester), '144/144');

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'a' * 145,
      );
      await tester.pump();

      expect(controller.text.length, 144);
      expect(counterText(tester), '144/144');
    });

    testWidgets('counts emoji as single characters', (tester) async {
      await pumpComposer(tester);

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        '😀😀😀',
      );
      await tester.pump();
      expect(counterText(tester), '3/144');
    });

    testWidgets('updates when text is deleted', (tester) async {
      await pumpComposer(tester);
      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'hello',
      );
      await tester.pump();
      expect(counterText(tester), '5/144');

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'he',
      );
      await tester.pump();
      expect(counterText(tester), '2/144');
    });

    testWidgets('supports multiline input', (tester) async {
      await pumpComposer(tester);

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'line1\nline2',
      );
      await tester.pump();
      expect(counterText(tester), '11/144');
    });

    testWidgets('displays the exceeded state for out-of-band input', (
      tester,
    ) async {
      await pumpComposer(tester);

      // A value that arrives outside the input formatter (e.g. a restored
      // draft) must be visible as exceeded and must not be sendable.
      controller.text = 'a' * 145;
      await tester.pump();
      expect(counterText(tester), '145/144');

      final sendIcon = tester.widget<Icon>(find.byIcon(Icons.send_rounded));
      expect(sendIcon.color, isNot(AppTheme.onSecondary));
    });
  });

  group('Counter colour states', () {
    testWidgets('keeps a muted neutral colour below 120 characters', (
      tester,
    ) async {
      final theme = AppTheme.lightTheme;
      await pumpComposer(tester, theme: theme);
      expectMutedSecondary(counterColor(tester), theme);

      await tester.enterText(inputField(), 'a' * 119);
      await tester.pump();
      expectMutedSecondary(counterColor(tester), theme);
      expect(counterColor(tester), isNot(AppTheme.warning));
      expect(counterColor(tester), isNot(theme.colorScheme.error));
    });

    testWidgets('mutes the neutral colour in the dark theme too', (
      tester,
    ) async {
      final theme = AppTheme.darkTheme;
      await pumpComposer(tester, theme: theme);
      expectMutedSecondary(counterColor(tester), theme);

      await tester.enterText(inputField(), 'a' * 119);
      await tester.pump();
      expectMutedSecondary(counterColor(tester), theme);
    });

    testWidgets('uses the warning colour from 120 to 143 characters', (
      tester,
    ) async {
      await pumpComposer(tester, theme: AppTheme.lightTheme);

      await tester.enterText(inputField(), 'a' * 120);
      await tester.pump();
      expect(counterColor(tester), AppTheme.warning);

      await tester.enterText(inputField(), 'a' * 143);
      await tester.pump();
      expect(counterColor(tester), AppTheme.warning);
    });

    testWidgets('uses the error colour at exactly 144 and stays sendable', (
      tester,
    ) async {
      final theme = AppTheme.lightTheme;
      var sent = 0;
      await pumpComposer(tester, theme: theme, onSend: () => sent++);

      await tester.enterText(inputField(), 'a' * 144);
      await tester.pump();

      expect(counterText(tester), '144/144');
      expect(counterColor(tester), theme.colorScheme.error);
      expect(counterColor(tester), isNot(AppTheme.warning));
      final counterStyle = tester
          .widget<Text>(find.byKey(const Key('message-counter')))
          .style!;
      expect(counterStyle.fontWeight, FontWeight.w700);

      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      expect(sent, 1);
    });

    testWidgets('uses the error colour above 144 and disables sending', (
      tester,
    ) async {
      final theme = AppTheme.lightTheme;
      var sent = 0;
      await pumpComposer(tester, theme: theme, onSend: () => sent++);

      // Out-of-band value (e.g. a restored draft): the formatter cannot
      // reject it, so the counter must show the exceeded state.
      controller.text = 'a' * 145;
      await tester.pump();

      expect(counterText(tester), '145/144');
      expect(counterColor(tester), theme.colorScheme.error);

      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      expect(sent, 0);
    });

    testWidgets('uses the dark-theme warning and error tokens', (tester) async {
      final theme = AppTheme.darkTheme;
      await pumpComposer(tester, theme: theme);

      await tester.enterText(inputField(), 'a' * 120);
      await tester.pump();
      expect(counterColor(tester), AppTheme.warning);

      await tester.enterText(inputField(), 'a' * 144);
      await tester.pump();
      expect(counterColor(tester), theme.colorScheme.error);
    });
  });

  group('Send button', () {
    Future<void> tapSend(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
    }

    testWidgets('is disabled for an empty composer', (tester) async {
      var sent = 0;
      await pumpComposer(tester, onSend: () => sent++);

      await tapSend(tester);
      expect(sent, 0);
    });

    testWidgets('is disabled for whitespace-only input', (tester) async {
      var sent = 0;
      await pumpComposer(tester, onSend: () => sent++);

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        '   ',
      );
      await tester.pump();
      await tapSend(tester);
      expect(sent, 0);
    });

    testWidgets('is enabled once text is entered', (tester) async {
      var sent = 0;
      await pumpComposer(tester, onSend: () => sent++);

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'hello',
      );
      await tester.pump();
      await tapSend(tester);
      expect(sent, 1);
    });
  });

  group('Theming', () {
    testWidgets('renders the counter in the light theme', (tester) async {
      await pumpComposer(tester, theme: AppTheme.lightTheme);
      expect(find.byKey(const Key('message-counter')), findsOneWidget);
    });

    testWidgets('renders the counter in the dark theme', (tester) async {
      await pumpComposer(tester, theme: AppTheme.darkTheme);
      expect(find.byKey(const Key('message-counter')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'hello',
      );
      await tester.pump();
      expect(counterText(tester), '5/144');
    });

    testWidgets('the counter keeps its position on a narrow screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await pumpComposer(tester);
      await tester.enterText(
        find.byKey(const Key('message-input-field')),
        'a' * 100,
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      final counterRect = tester.getRect(
        find.byKey(const Key('message-counter')),
      );
      final screenRect = tester.getRect(find.byType(MaterialApp));
      expect(counterRect.right, lessThanOrEqualTo(screenRect.right));
      expect(counterRect.width, greaterThan(0));
    });

    testWidgets('uses a muted but readable placeholder in both themes', (
      tester,
    ) async {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await pumpComposer(tester, theme: theme);
        final color = hintColor(tester);
        expectMutedSecondary(color, theme);
        expect(color, isNot(theme.colorScheme.onSurface));
      }
    });
  });

  group('Counter layout', () {
    testWidgets('renders on a single line at the limit', (tester) async {
      await pumpComposer(tester);
      await tester.enterText(inputField(), 'a' * 144);
      await tester.pump();

      final counter = find.byKey(const Key('message-counter'));
      final counterWidget = tester.widget<Text>(counter);
      expect(counterWidget.maxLines, 1);
      expect(counterWidget.softWrap, isFalse);
      // A wrapped counter is two text lines tall (~2 x line height).
      expect(tester.getSize(counter).height, lessThan(24));
    });

    testWidgets('does not wrap or overlap at 150% text scale', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await pumpComposer(tester, textScaler: const TextScaler.linear(1.5));
      await tester.enterText(inputField(), 'a' * 144);
      await tester.pump();

      expect(tester.takeException(), isNull);
      final counterRect = tester.getRect(
        find.byKey(const Key('message-counter')),
      );
      final sendRect = tester.getRect(find.byIcon(Icons.send_rounded));
      expect(counterRect.height, lessThan(32));
      expect(counterRect.right, lessThanOrEqualTo(sendRect.left));
    });
  });

  group('Composer layout', () {
    testWidgets('is a compact single row when empty', (tester) async {
      await pumpComposer(tester);

      final barHeight = tester.getSize(find.byType(MessageInputBar)).height;
      expect(barHeight, lessThanOrEqualTo(52));
      expect(
        tester.getSize(find.byKey(const Key('message-input-container'))).height,
        lessThanOrEqualTo(42),
      );
      expect(
        tester.getSize(find.byKey(const Key('message-send-button'))),
        const Size(40, 40),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('aligns the hint, counter, and send button precisely', (
      tester,
    ) async {
      await pumpComposer(tester);

      final fieldRect = tester.getRect(
        find.byKey(const Key('message-input-container')),
      );
      final sendRect = tester.getRect(
        find.byKey(const Key('message-send-button')),
      );
      final hintRect = tester.getRect(find.text('Message'));
      final counterRect = tester.getRect(
        find.byKey(const Key('message-counter')),
      );

      // The empty field and the separate send button share one horizontal
      // centre line.
      expect((fieldRect.center.dy - sendRect.center.dy).abs(), lessThan(1));
      // The placeholder is vertically centred inside the field.
      expect((hintRect.center.dy - fieldRect.center.dy).abs(), lessThan(1.5));
      // The counter sits in the trailing bottom corner without touching the
      // field edge or the send button.
      expect(fieldRect.bottom - counterRect.bottom, closeTo(10, 1));
      expect(counterRect.right, lessThanOrEqualTo(fieldRect.right - 10));
      expect(counterRect.right, lessThan(sendRect.left));
    });

    testWidgets('grows for a few lines and then scrolls internally', (
      tester,
    ) async {
      await pumpComposer(tester);

      controller.text = List.filled(10, 'line').join('\n');
      await tester.pump();

      expect(tester.takeException(), isNull);
      final fieldHeight = tester.getSize(inputField()).height;
      expect(fieldHeight, greaterThan(60));
      expect(fieldHeight, lessThanOrEqualTo(132));
      expect(find.byKey(const Key('message-counter')), findsOneWidget);
    });

    testWidgets('the send button keeps its horizontal anchor as text grows', (
      tester,
    ) async {
      await pumpComposer(tester);
      final before = tester.getTopLeft(
        find.byKey(const Key('message-send-button')),
      );

      await tester.enterText(inputField(), 'a' * 144);
      await tester.pump();

      final after = tester.getTopLeft(
        find.byKey(const Key('message-send-button')),
      );
      expect(after.dx, before.dx);
    });

    testWidgets('keeps a multiline draft inside a narrow width', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await pumpComposer(tester);
      controller.text = List.filled(5, 'narrow line').join('\n');
      await tester.pump();

      expect(tester.takeException(), isNull);
      final fieldRect = tester.getRect(
        find.byKey(const Key('message-input-container')),
      );
      final counterRect = tester.getRect(
        find.byKey(const Key('message-counter')),
      );
      final sendRect = tester.getRect(
        find.byKey(const Key('message-send-button')),
      );
      expect(fieldRect.height, lessThanOrEqualTo(132));
      expect(counterRect.bottom, lessThanOrEqualTo(fieldRect.bottom));
      expect(counterRect.right, lessThanOrEqualTo(fieldRect.right));
      expect(counterRect.right, lessThan(sendRect.left));
    });

    testWidgets(
      'very narrow composers hide the counter instead of overflowing',
      (tester) async {
        await pumpComposer(tester, surfaceSize: const Size(80, 640));

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('message-counter')), findsNothing);
        expect(find.byKey(const Key('message-send-button')), findsOneWidget);
      },
    );
  });
}

double _contrastRatio(Color first, Color second) {
  final firstLuminance = first.computeLuminance();
  final secondLuminance = second.computeLuminance();
  final lighter = firstLuminance > secondLuminance
      ? firstLuminance
      : secondLuminance;
  final darker = firstLuminance > secondLuminance
      ? secondLuminance
      : firstLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}
