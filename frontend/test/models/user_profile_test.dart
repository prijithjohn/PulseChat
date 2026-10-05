import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/user/domain/models/block_status.dart';
import 'package:pulsechat/features/user/domain/models/blocked_user.dart';
import 'package:pulsechat/features/user/domain/models/user_profile.dart';
import 'package:pulsechat/features/user/domain/models/user_search_result.dart';

void main() {
  group('UserProfile Model Tests', () {
    test(
      'UserProfile fromJson and toJson deserialize and serialize correctly',
      () {
        final json = {
          'id': 'user-123',
          'name': 'John Doe',
          'email': 'john.doe@enterprise.io',
          'phone': '+15550192834',
          'bio': 'Software Engineer',
          'is_verified': true,
          'is_active': true,
          'created_at': '2026-10-05T12:00:00.000Z',
          'updated_at': '2026-10-05T12:30:00.000Z',
        };

        final profile = UserProfile.fromJson(json);

        expect(profile.id, 'user-123');
        expect(profile.name, 'John Doe');
        expect(profile.email, 'john.doe@enterprise.io');
        expect(profile.phone, '+15550192834');
        expect(profile.bio, 'Software Engineer');
        expect(profile.isVerified, isTrue);
        expect(profile.isActive, isTrue);

        final serialized = profile.toJson();
        expect(serialized['id'], 'user-123');
        expect(serialized['name'], 'John Doe');
        expect(serialized['bio'], 'Software Engineer');
      },
    );

    test('UserSearchResult fromJson and copyWith work as expected', () {
      final json = {
        'id': 'user-456',
        'name': 'Jane Smith',
        'phone': '+15550192835',
        'bio': 'Designer',
        'is_active': true,
        'is_blocked': false,
      };

      final searchResult = UserSearchResult.fromJson(json);
      expect(searchResult.name, 'Jane Smith');
      expect(searchResult.isBlocked, isFalse);

      final updated = searchResult.copyWith(isBlocked: true);
      expect(updated.isBlocked, isTrue);
      expect(updated.name, 'Jane Smith');
    });

    test('BlockedUser and BlockStatus deserialize correctly', () {
      final blockedJson = {
        'id': 'block-789',
        'blocked_user_id': 'user-999',
        'name': 'Spam User',
        'phone': '+15559999999',
        'created_at': '2026-10-05T12:00:00.000Z',
      };
      final blockedUser = BlockedUser.fromJson(blockedJson);
      expect(blockedUser.blockedUserId, 'user-999');
      expect(blockedUser.name, 'Spam User');

      final statusJson = {
        'is_blocked': true,
        'blocked_by_me': true,
        'blocked_by_them': false,
      };
      final status = BlockStatus.fromJson(statusJson);
      expect(status.isBlocked, isTrue);
      expect(status.blockedByMe, isTrue);
      expect(status.blockedByThem, isFalse);
    });
  });
}
