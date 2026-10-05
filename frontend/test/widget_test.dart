import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pulsechat/main.dart';

void main() {
  testWidgets('PulseChatApp launches and displays Welcome screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: PulseChatApp()));
    await tester.pumpAndSettle();

    // Verify that the welcome screen branding is rendered.
    expect(find.text('PulseChat'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
  });
}
