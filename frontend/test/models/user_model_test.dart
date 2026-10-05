import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/auth/domain/models/user_model.dart';

void main() {
  group('UserModel', () {
    test('fromJson and toJson deserialize and serialize correctly', () {
      final json = {
        'id': 'usr_123',
        'name': 'Test User',
        'email': 'user@example.com',
        'phone': '+1234567890',
        'is_verified': true,
        'is_active': true,
        'created_at': '2026-01-01T00:00:00.000Z',
      };

      final user = UserModel.fromJson(json);
      expect(user.id, 'usr_123');
      expect(user.name, 'Test User');
      expect(user.email, 'user@example.com');
      expect(user.phone, '+1234567890');
      expect(user.isVerified, true);
      expect(user.isActive, true);
      expect(user.createdAt, DateTime.parse('2026-01-01T00:00:00.000Z'));

      final serialized = user.toJson();
      expect(serialized['id'], 'usr_123');
      expect(serialized['name'], 'Test User');
      expect(serialized['email'], 'user@example.com');
      expect(serialized['phone'], '+1234567890');
      expect(serialized['is_verified'], true);
      expect(serialized['is_active'], true);
    });
  });
}
