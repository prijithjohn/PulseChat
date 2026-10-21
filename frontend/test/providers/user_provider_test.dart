import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/user/data/user_repository.dart';
import 'package:pulsechat/features/user/domain/models/blocked_user.dart';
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

    test('DiscoveryState query and state mutations', () {
      const state = DiscoveryState();
      expect(state.query, isEmpty);
      expect(state.results, isEmpty);

      final updated = state.copyWith(query: 'Alice');
      expect(updated.query, 'Alice');
    });

    test('ProviderContainer reads user providers correctly', () async {
      final container = ProviderContainer(
        overrides: [
          userRepositoryProvider.overrideWithValue(_FakeUserRepository()),
        ],
      );
      addTearDown(container.dispose);

      final profileState = container.read(profileNotifierProvider);
      expect(profileState.profile, isNull);

      final discoveryState = container.read(discoveryNotifierProvider);
      expect(discoveryState.query, isEmpty);
      expect(discoveryState.results, isEmpty);

      // Let the deferred profile load finish before the container is disposed.
      await Future<void>.delayed(Duration.zero);
    });

    test('BlockActionsNotifier persists block and unblock remotely', () async {
      final repository = _FakeUserRepository();
      final container = ProviderContainer(
        overrides: [userRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(blockActionsProvider.notifier);
      final blockFuture = notifier.setBlocked('peer-1', blocked: true);
      expect(container.read(blockActionsProvider), contains('peer-1'));

      expect(await blockFuture, isNull);
      expect(repository.blockCalls, ['peer-1']);
      expect(container.read(blockActionsProvider), isEmpty);

      expect(await notifier.setBlocked('peer-1', blocked: false), isNull);
      expect(repository.unblockCalls, ['peer-1']);
    });
  });
}

class _FakeUserRepository extends UserRepository {
  _FakeUserRepository() : super(dio: Dio());

  final List<String> blockCalls = [];
  final List<String> unblockCalls = [];

  @override
  Future<UserProfile> getProfile() async => UserProfile(
    id: 'me-1',
    name: 'User One',
    email: 'user@example.com',
    phone: '+15550001111',
    isVerified: true,
    isActive: true,
    createdAt: DateTime.utc(2026),
  );

  @override
  Future<BlockedUser> blockUser(String blockedUserId) async {
    blockCalls.add(blockedUserId);
    return BlockedUser(
      id: 'block-1',
      blockedUserId: blockedUserId,
      name: 'Peer One',
      phone: '+15550002222',
      createdAt: DateTime.utc(2026, 10, 20),
    );
  }

  @override
  Future<void> unblockUser(String blockedUserId) async {
    unblockCalls.add(blockedUserId);
  }
}
