import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_detail.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_participant_summary.dart';
import 'package:pulsechat/features/conversation/domain/models/conversation_summary.dart';

void main() {
  group('Conversation Models Unit Tests', () {
    test(
      'ConversationParticipantSummary fromJson and toJson work correctly',
      () {
        final json = {
          'id': 'user-123',
          'name': 'Sarah Jenkins',
          'phone': '+15551234567',
          'bio': 'Software engineer',
          'avatar_url': null,
          'is_active': true,
          'is_blocked': false,
        };

        final participant = ConversationParticipantSummary.fromJson(json);

        expect(participant.id, 'user-123');
        expect(participant.name, 'Sarah Jenkins');
        expect(participant.phone, '+15551234567');
        expect(participant.bio, 'Software engineer');
        expect(participant.isActive, isTrue);
        expect(participant.isBlocked, isFalse);

        final outJson = participant.toJson();
        expect(outJson['id'], 'user-123');
        expect(outJson['name'], 'Sarah Jenkins');
      },
    );

    test('ConversationSummary fromJson and copyWith work correctly', () {
      final now = DateTime.now();
      final json = {
        'id': 'conv-456',
        'participant': {
          'id': 'user-789',
          'name': 'David Chen',
          'phone': '+15559876543',
          'bio': null,
          'avatar_url': null,
          'is_active': true,
          'is_blocked': false,
        },
        'unread_count': 3,
        'is_pinned': true,
        'is_archived': false,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
        'last_activity_at': now.toIso8601String(),
      };

      final summary = ConversationSummary.fromJson(json);

      expect(summary.id, 'conv-456');
      expect(summary.participant.name, 'David Chen');
      expect(summary.unreadCount, 3);
      expect(summary.isPinned, isTrue);
      expect(summary.isArchived, isFalse);

      final updated = summary.copyWith(unreadCount: 0, isPinned: false);
      expect(updated.unreadCount, 0);
      expect(updated.isPinned, isFalse);
      expect(updated.id, 'conv-456');
    });

    test('ConversationDetail fromJson parses multiple participants', () {
      final now = DateTime.now();
      final json = {
        'id': 'conv-detail-1',
        'participants': [
          {
            'id': 'u1',
            'name': 'Alice',
            'phone': '+1111111111',
            'is_active': true,
            'is_blocked': false,
          },
          {
            'id': 'u2',
            'name': 'Bob',
            'phone': '+2222222222',
            'is_active': false,
            'is_blocked': false,
          },
        ],
        'unread_count': 0,
        'is_pinned': false,
        'is_archived': false,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
        'last_activity_at': now.toIso8601String(),
      };

      final detail = ConversationDetail.fromJson(json);

      expect(detail.id, 'conv-detail-1');
      expect(detail.participants.length, 2);
      expect(detail.participants[0].name, 'Alice');
      expect(detail.participants[1].name, 'Bob');
      expect(detail.participants[1].isActive, isFalse);
    });
  });
}
