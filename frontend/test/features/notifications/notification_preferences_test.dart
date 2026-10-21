import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/notifications/application/notification_preferences.dart';

void main() {
  group('Notification preferences', () {
    test('in-app alerts are enabled by default', () async {
      final container = ProviderContainer(
        overrides: [
          notificationPreferenceStoreProvider.overrideWithValue(
            InMemoryNotificationPreferenceStore(),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(notificationPreferencesProvider).showInAppAlerts,
        isTrue,
      );
    });

    test(
      'the preference is persisted and restored on the next start',
      () async {
        final store = InMemoryNotificationPreferenceStore();
        final container = ProviderContainer(
          overrides: [
            notificationPreferenceStoreProvider.overrideWithValue(store),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(notificationPreferencesProvider.notifier)
            .setShowInAppAlerts(false);

        expect(
          container.read(notificationPreferencesProvider).showInAppAlerts,
          isFalse,
        );
        expect((await store.load()).showInAppAlerts, isFalse);

        final restored = ProviderContainer(
          overrides: [
            notificationPreferenceStoreProvider.overrideWithValue(store),
          ],
        );
        addTearDown(restored.dispose);
        await restored.read(notificationPreferencesProvider.notifier).restore();

        expect(
          restored.read(notificationPreferencesProvider).showInAppAlerts,
          isFalse,
        );
      },
    );

    test('an explicit choice is not reverted by a later restore', () async {
      final store = InMemoryNotificationPreferenceStore();
      final container = ProviderContainer(
        overrides: [
          notificationPreferenceStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(notificationPreferencesProvider.notifier)
          .setShowInAppAlerts(false);
      await container.read(notificationPreferencesProvider.notifier).restore();

      expect(
        container.read(notificationPreferencesProvider).showInAppAlerts,
        isFalse,
      );
    });
  });
}
