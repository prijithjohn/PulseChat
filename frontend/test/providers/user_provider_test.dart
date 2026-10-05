import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/user/domain/models/user_profile.dart';
import 'package:pulsechat/features/user/presentation/providers/user_provider.dart';

void main() {
  group('User Providers Tests', () {
    test('ProfileState initial values and copyWith', () {
      const state = ProfileState();
      expect(state.isLoading, isFalse);
      expect(state.profile, isNull);
      expect(state.error, isNull);

      final profile = UserProfile(
        id: '1',
        name: 'Test',
        email: 'test@pulsecomm.org',
        phone: '+15551234567',
        isVerified: true,
        isActive: true,
        createdAt: DateTime.now(),
      );

      final updated = state.copyWith(profile: profile, isLoading: true);
      expect(updated.profile?.name, 'Test');
      expect(updated.isLoading, isTrue);
    });

    test('DiscoveryState mode switching and state mutations', () {
      const state = DiscoveryState();
      expect(state.mode, SearchMode.phone);
      expect(state.results, isEmpty);

      final updated = state.copyWith(mode: SearchMode.name, query: 'Alice');
      expect(updated.mode, SearchMode.name);
      expect(updated.query, 'Alice');
    });

    test('ProviderContainer reads user providers correctly', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final profileState = container.read(profileNotifierProvider);
      expect(profileState.profile, isNull);

      final discoveryState = container.read(discoveryNotifierProvider);
      expect(discoveryState.mode, SearchMode.phone);
    });
  });
}
