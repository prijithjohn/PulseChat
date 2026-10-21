import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/presence/presence_provider.dart';
import 'package:pulsechat/core/theme/app_theme.dart';
import 'package:pulsechat/features/conversation/presentation/screens/chat_screen.dart';

void main() {
  Future<void> pumpBar(
    WidgetTester tester, {
    required Size size,
    bool canCall = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0051D5)),
    );
    AppTheme.bindTheme(theme);

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          appBar: ChatAppBar(
            name: 'A very long display name that must ellipsize',
            phone: '+15550002222',
            isActive: true,
            peerPresence: PresenceStatus.online,
            isTyping: false,
            canCall: canCall,
            onBack: () {},
            onOpenInfo: () {},
            onVoiceCall: () {},
            onVideoCall: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('wide chat header keeps both call actions', (tester) async {
    await pumpBar(tester, size: const Size(400, 700));

    expect(find.byTooltip('Voice Call'), findsOneWidget);
    expect(find.byTooltip('Video Call'), findsOneWidget);
    expect(find.byKey(const Key('chat_call_menu')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact chat header uses one call menu without overflow', (
    tester,
  ) async {
    var voiceCalls = 0;
    var videoCalls = 0;

    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0051D5)),
    );
    AppTheme.bindTheme(theme);

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          appBar: ChatAppBar(
            name: 'A very long display name that must ellipsize',
            phone: '+15550002222',
            isActive: true,
            peerPresence: PresenceStatus.online,
            isTyping: false,
            canCall: true,
            onBack: () {},
            onOpenInfo: () {},
            onVoiceCall: () => voiceCalls++,
            onVideoCall: () => videoCalls++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat_call_menu')), findsOneWidget);
    expect(find.byTooltip('Voice Call'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('chat_call_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chat_call_voice')));
    await tester.pumpAndSettle();
    expect(voiceCalls, 1);
    expect(videoCalls, 0);
  });

  testWidgets('chat header has no flex overflow at very narrow widths', (
    tester,
  ) async {
    for (final width in [220.0, 160.0, 100.0, 80.0, 70.0]) {
      await pumpBar(tester, size: Size(width, 700));
      expect(
        tester.takeException(),
        isNull,
        reason: 'chat AppBar overflowed at ${width}px',
      );
    }
  });
}
