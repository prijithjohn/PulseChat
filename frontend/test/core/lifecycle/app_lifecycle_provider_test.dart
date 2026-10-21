import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/lifecycle/app_lifecycle_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('publishes binding lifecycle transitions app-wide', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(appLifecycleProvider, (_, _) {});

    expect(container.read(appLifecycleProvider), AppLifecyclePhase.resumed);

    final binding = TestWidgetsFlutterBinding.instance;

    // hidden -> paused is the path that fires when the Android app is
    // backgrounded.
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(appLifecycleProvider), AppLifecyclePhase.hidden);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(appLifecycleProvider), AppLifecyclePhase.paused);

    // Resuming (fresh app return) is published again for reconnects.
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(appLifecycleProvider), AppLifecyclePhase.resumed);
  });

  test('update ignores no-op phase changes', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(appLifecycleProvider.notifier);
    container.listen(appLifecycleProvider, (_, _) {});

    final before = container.read(appLifecycleProvider);
    notifier.update(before);
    expect(container.read(appLifecycleProvider), before);

    notifier.update(AppLifecyclePhase.paused);
    expect(container.read(appLifecycleProvider), AppLifecyclePhase.paused);
  });
}
