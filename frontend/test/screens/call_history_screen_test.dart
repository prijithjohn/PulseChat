import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pulsechat/features/auth/domain/models/auth_state.dart';
import 'package:pulsechat/features/auth/domain/models/user_model.dart';
import 'package:pulsechat/features/auth/presentation/providers/auth_provider.dart';
import 'package:pulsechat/features/call/data/call_repository.dart';
import 'package:pulsechat/features/call/domain/models/call_log_entry.dart';
import 'package:pulsechat/features/call/domain/models/call_state.dart';
import 'package:pulsechat/features/call/presentation/providers/call_history_provider.dart';
import 'package:pulsechat/features/call/presentation/providers/call_provider.dart';
import 'package:pulsechat/features/call/presentation/screens/call_history_screen.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_participant_summary.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_summary.dart';
import 'package:pulsechat/features/conversation/presentation/providers/conversation_provider.dart';

typedef _RecordedCall = ({String userId, String conversationId, bool isVideo});

void main() {
  testWidgets('call rows fit the narrow viewport without a bottom overflow', (
    tester,
  ) async {
    // The reported environment: DevTools iPhone SE preset, 375x667 @1x.
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpCallHistory(tester);

    expect(tester.takeException(), isNull);
    expect(find.byType(CallHistoryScreen), findsOneWidget);
    expect(find.byType(ListTile), findsAtLeastNWidgets(2));

    // Call metadata uses the proper Unicode middle dot (U+00B7), not the
    // mojibake sequence (U+00C2 U+00B7) that earlier builds rendered.
    expect(find.text('Outgoing \u00B7 Video \u00B7 00:14'), findsOneWidget);
    expect(find.text('Incoming \u00B7 Voice'), findsOneWidget);
    expect(find.textContaining('\u00C2'), findsNothing);
  });

  testWidgets('voice and video rows each render exactly one matching action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpCallHistory(tester);

    final videoAction = find.byKey(const Key('call-type-icon-call-1'));
    expect(videoAction, findsOneWidget);
    expect(
      find.descendant(
        of: videoAction,
        matching: find.byIcon(Icons.videocam_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: videoAction,
        matching: find.byIcon(Icons.phone_rounded),
      ),
      findsNothing,
    );

    final voiceAction = find.byKey(const Key('call-type-icon-call-2'));
    expect(voiceAction, findsOneWidget);
    expect(
      find.descendant(
        of: voiceAction,
        matching: find.byIcon(Icons.phone_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: voiceAction,
        matching: find.byIcon(Icons.videocam_rounded),
      ),
      findsNothing,
    );

    // No row anywhere shows both call-action icons.
    expect(find.byIcon(Icons.phone_rounded), findsOneWidget);
    expect(find.byIcon(Icons.videocam_rounded), findsOneWidget);

    final videoButton = tester.widget<IconButton>(
      find.descendant(of: videoAction, matching: find.byType(IconButton)),
    );
    expect(videoButton.tooltip, 'Video call');
  });

  testWidgets('a video history row starts a video call for its peer', (
    tester,
  ) async {
    final harness = await _pumpCallHistory(tester);

    await tester.tap(find.byKey(const Key('call-type-icon-call-1')));
    await tester.pump();

    expect(harness.calls, [
      (userId: 'u-2', conversationId: 'conv-1', isVideo: true),
    ]);
    expect(find.text('Call conv-1'), findsOneWidget);
  });

  testWidgets('a missed voice row returns the call as voice', (tester) async {
    final harness = await _pumpCallHistory(tester);

    // The incoming missed call still exposes a call-back action; it must use
    // the persisted voice type, not the display label.
    expect(find.text('Incoming \u00B7 Voice'), findsOneWidget);

    await tester.tap(find.byKey(const Key('call-type-icon-call-2')));
    await tester.pump();

    expect(harness.calls, [
      (userId: 'u-3', conversationId: 'conv-2', isVideo: false),
    ]);
    expect(find.text('Call conv-2'), findsOneWidget);
  });

  testWidgets('a blocked contact shows feedback instead of starting a call', (
    tester,
  ) async {
    final harness = await _pumpCallHistory(
      tester,
      conversation: _blockedConversation,
    );

    await tester.tap(find.byKey(const Key('call-type-icon-call-1')));
    await tester.pump();

    expect(harness.calls, isEmpty);
    expect(
      find.text('Unblock this contact before starting a call.'),
      findsOneWidget,
    );
  });
}

Future<_CallHistoryHarness> _pumpCallHistory(
  WidgetTester tester, {
  List<CallLogEntry>? entries,
  ConversationSummary? conversation,
}) async {
  final calls = <_RecordedCall>[];
  final historyEntries = entries ?? _entries;
  final container = ProviderContainer(
    overrides: [
      authNotifierProvider.overrideWith(
        () => _AuthenticatedCallHistoryNotifier('me-1'),
      ),
      callRepositoryProvider.overrideWith(
        (ref) => _FakeCallRepository(historyEntries),
      ),
      callProvider.overrideWith(() => _FakeCallNotifier(calls)),
    ],
  );
  addTearDown(container.dispose);

  if (conversation != null) {
    container
        .read(conversationListProvider.notifier)
        .upsertSummary(conversation);
  }

  final router = GoRouter(
    initialLocation: '/calls',
    routes: [
      GoRoute(
        path: '/calls',
        builder: (context, state) => const CallHistoryScreen(),
      ),
      GoRoute(
        path: '/call/:id',
        builder: (context, state) => Scaffold(
          body: Center(child: Text('Call ${state.pathParameters['id']}')),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0051D5)),
        ),
        routerConfig: router,
      ),
    ),
  );
  // First pump shows the loading spinner; second settles the row build.
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(seconds: 1));

  return _CallHistoryHarness(calls: calls);
}

class _CallHistoryHarness {
  const _CallHistoryHarness({required this.calls});

  final List<_RecordedCall> calls;
}

final List<CallLogEntry> _entries = [
  CallLogEntry(
    id: 'call-1',
    conversationId: 'conv-1',
    callerId: 'me-1',
    calleeId: 'u-2',
    isVideo: true,
    status: 'ended',
    // With a duration: renders "Outgoing · Video · 00:14".
    connectedAt: DateTime.utc(2026, 10, 18, 11, 36, 0),
    endedAt: DateTime.utc(2026, 10, 18, 11, 36, 14),
    initiatedAt: DateTime.utc(2026, 10, 18, 11, 35, 50),
  ),
  CallLogEntry(
    id: 'call-2',
    conversationId: 'conv-2',
    callerId: 'u-3',
    calleeId: 'me-1',
    isVideo: false,
    status: 'missed',
    // Missed: renders "Incoming · Voice" with no duration.
    initiatedAt: DateTime.utc(2026, 10, 17, 12, 10, 0),
  ),
];

final ConversationSummary _blockedConversation = ConversationSummary(
  id: 'conv-1',
  participant: const ConversationParticipantSummary(
    id: 'u-2',
    name: 'Blocked Peer',
    phone: '+15550002222',
    isBlocked: true,
  ),
  createdAt: DateTime.utc(2026, 10, 17),
  updatedAt: DateTime.utc(2026, 10, 18),
  lastActivityAt: DateTime.utc(2026, 10, 18),
);

class _FakeCallRepository extends CallRepository {
  _FakeCallRepository(this.items) : super(dio: Dio());

  final List<CallLogEntry> items;

  @override
  Future<List<CallLogEntry>> listCallHistory({
    int limit = 50,
    int offset = 0,
  }) async => List<CallLogEntry>.of(items);
}

class _FakeCallNotifier extends CallNotifier {
  _FakeCallNotifier(this.calls);

  final List<_RecordedCall> calls;

  @override
  CallState build() => const CallState();

  @override
  Future<void> initiateCall({
    required String conversationId,
    required String targetUserId,
    required String targetUserName,
    required bool isVideo,
  }) async {
    calls.add((
      userId: targetUserId,
      conversationId: conversationId,
      isVideo: isVideo,
    ));
    state = CallState(
      status: CallStatus.calling,
      conversationId: conversationId,
      peerId: targetUserId,
      peerName: targetUserName,
      isVideo: isVideo,
    );
  }
}

class _AuthenticatedCallHistoryNotifier extends AuthNotifier {
  _AuthenticatedCallHistoryNotifier(this.userId);

  final String userId;

  @override
  AuthState build() => AuthState.authenticated(
    UserModel(
      id: userId,
      name: 'User One',
      email: 'user@example.com',
      phone: '+15550001111',
      isVerified: true,
      isActive: true,
      createdAt: DateTime.utc(2026),
    ),
  );
}
