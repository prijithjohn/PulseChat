import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/user_repository.dart';
import '../../domain/models/blocked_user.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/models/user_search_result.dart';

final userRepositoryProvider = Provider<UserRepository>((ref) {
  return UserRepository();
});

// ---------------------------------------------------------------------------
// Profile State & Notifier
// ---------------------------------------------------------------------------

class ProfileState {
  final UserProfile? profile;
  final bool isLoading;
  final String? error;

  const ProfileState({this.profile, this.isLoading = false, this.error});

  ProfileState copyWith({
    UserProfile? profile,
    bool? isLoading,
    String? error,
  }) {
    return ProfileState(
      profile: profile ?? this.profile,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

class ProfileNotifier extends Notifier<ProfileState> {
  late final UserRepository _userRepository;

  @override
  ProfileState build() {
    _userRepository = ref.watch(userRepositoryProvider);
    Future.microtask(() => loadProfile());
    return const ProfileState();
  }

  Future<void> loadProfile() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final profile = await _userRepository.getProfile();
      state = state.copyWith(profile: profile, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<bool> updateProfile({String? name, String? bio}) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final updated = await _userRepository.updateProfile(name: name, bio: bio);
      state = state.copyWith(profile: updated, isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  Future<bool> deactivateAccount() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _userRepository.deactivateAccount();
      await ref.read(authNotifierProvider.notifier).logout();
      state = const ProfileState();
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }
}

final profileNotifierProvider = NotifierProvider<ProfileNotifier, ProfileState>(
  ProfileNotifier.new,
);

// ---------------------------------------------------------------------------
// Discovery State & Notifier
// ---------------------------------------------------------------------------

class DiscoveryState {
  final String query;
  final List<UserSearchResult> results;
  final bool isLoading;
  final String? error;

  const DiscoveryState({
    this.query = '',
    this.results = const [],
    this.isLoading = false,
    this.error,
  });

  DiscoveryState copyWith({
    String? query,
    List<UserSearchResult>? results,
    bool? isLoading,
    String? error,
  }) {
    return DiscoveryState(
      query: query ?? this.query,
      results: results ?? this.results,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

class DiscoveryNotifier extends Notifier<DiscoveryState> {
  late final UserRepository _userRepository;

  @override
  DiscoveryState build() {
    _userRepository = ref.watch(userRepositoryProvider);
    return const DiscoveryState();
  }

  Future<void> search(String query) async {
    state = state.copyWith(query: query, isLoading: true, error: null);
    try {
      final results = await _userRepository.searchUsers(query: query);
      state = state.copyWith(results: results, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> toggleBlock(UserSearchResult user) async {
    try {
      if (user.isBlocked) {
        await _userRepository.unblockUser(user.id);
      } else {
        await _userRepository.blockUser(user.id);
      }
      // Update local item
      final updatedResults = state.results.map((u) {
        if (u.id == user.id) {
          return u.copyWith(isBlocked: !user.isBlocked);
        }
        return u;
      }).toList();
      state = state.copyWith(results: updatedResults);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }
}

final discoveryNotifierProvider =
    NotifierProvider<DiscoveryNotifier, DiscoveryState>(DiscoveryNotifier.new);

// ---------------------------------------------------------------------------
// Blocked Users State & Notifier
// ---------------------------------------------------------------------------

class BlockedUsersState {
  final List<BlockedUser> blockedUsers;
  final bool isLoading;
  final String? error;

  const BlockedUsersState({
    this.blockedUsers = const [],
    this.isLoading = false,
    this.error,
  });

  BlockedUsersState copyWith({
    List<BlockedUser>? blockedUsers,
    bool? isLoading,
    String? error,
  }) {
    return BlockedUsersState(
      blockedUsers: blockedUsers ?? this.blockedUsers,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

class BlockedUsersNotifier extends Notifier<BlockedUsersState> {
  late final UserRepository _userRepository;

  @override
  BlockedUsersState build() {
    _userRepository = ref.watch(userRepositoryProvider);
    Future.microtask(() => loadBlockedUsers());
    return const BlockedUsersState();
  }

  Future<void> loadBlockedUsers() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final list = await _userRepository.getBlockedUsers();
      state = state.copyWith(blockedUsers: list, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<bool> unblock(String blockedUserId) async {
    try {
      await _userRepository.unblockUser(blockedUserId);
      state = state.copyWith(
        blockedUsers: state.blockedUsers
            .where((u) => u.blockedUserId != blockedUserId)
            .toList(),
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }
}

final blockedUsersNotifierProvider =
    NotifierProvider<BlockedUsersNotifier, BlockedUsersState>(
      BlockedUsersNotifier.new,
    );

// ---------------------------------------------------------------------------
// Block / Unblock actions (contact profile)
// ---------------------------------------------------------------------------

/// Tracks which contact ids currently have a block/unblock request in flight.
///
/// The backend remains the source of truth: the local conversation snapshot is
/// only updated after the request succeeds.
class BlockActionsNotifier extends Notifier<Set<String>> {
  late final UserRepository _userRepository;

  @override
  Set<String> build() {
    _userRepository = ref.watch(userRepositoryProvider);
    return const {};
  }

  bool isBusy(String userId) => state.contains(userId);

  /// Persists a block/unblock remotely.
  ///
  /// Returns `null` on success or a user-facing error message. Repeated taps
  /// for the same contact while a request is in flight are ignored.
  Future<String?> setBlocked(String userId, {required bool blocked}) async {
    if (state.contains(userId)) return null;
    state = {...state, userId};
    try {
      if (blocked) {
        await _userRepository.blockUser(userId);
      } else {
        await _userRepository.unblockUser(userId);
      }
      return null;
    } on DioException catch (e) {
      final data = e.response?.data;
      if (data is Map && data['detail'] != null) {
        return data['detail'].toString();
      }
      return blocked
          ? 'Could not block this contact.'
          : 'Could not unblock this contact.';
    } catch (_) {
      return blocked
          ? 'Could not block this contact.'
          : 'Could not unblock this contact.';
    } finally {
      state = {...state}..remove(userId);
    }
  }
}

final blockActionsProvider =
    NotifierProvider<BlockActionsNotifier, Set<String>>(
      BlockActionsNotifier.new,
    );
