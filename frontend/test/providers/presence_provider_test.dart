import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/core/presence/presence_provider.dart';

void main() {
  group('PresenceNotifier', () {
    test('defaults an unknown user to offline', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        container.read(presenceProvider).statusFor('missing'),
        PresenceStatus.offline,
      );
      expect(
        container.read(presenceProvider).statusFor(null),
        PresenceStatus.offline,
      );
    });

    test('set updates and de-duplicates a single user', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(presenceProvider.notifier);

      notifier.set('u1', PresenceStatus.online);
      expect(
        container.read(presenceProvider).statusFor('u1'),
        PresenceStatus.online,
      );

      notifier.set('u1', PresenceStatus.inCall);
      expect(
        container.read(presenceProvider).statusFor('u1'),
        PresenceStatus.inCall,
      );

      // Idempotent writes must not throw or change the value.
      final before = container.read(presenceProvider);
      notifier.set('u1', PresenceStatus.inCall);
      expect(identical(container.read(presenceProvider), before), isTrue);
    });

    test('seed merges a snapshot without clobbering other users', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(presenceProvider.notifier);

      notifier.set('u1', PresenceStatus.online);
      notifier.seed({
        'u2': PresenceStatus.offline,
        'u3': PresenceStatus.inCall,
      });

      final state = container.read(presenceProvider);
      expect(state.statusFor('u1'), PresenceStatus.online);
      expect(state.statusFor('u2'), PresenceStatus.offline);
      expect(state.statusFor('u3'), PresenceStatus.inCall);
    });
  });
}
