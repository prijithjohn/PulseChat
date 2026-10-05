import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pulsechat/main.dart';

void main() {
  testWidgets('PulseChat Foundation renders correctly', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: PulseChatApp()));

    // Verify that our foundation text is found.
    expect(find.text('PulseChat Foundation'), findsOneWidget);
  });
}
