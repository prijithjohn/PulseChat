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
    test('ConversationSummary parses last message preview and presence', () {
      final now = DateTime.now();
      final json = {
        'id': 'conv-999',
        'participant': {
          'id': 'user-42',
          'name': 'Priya',
          'phone': '+15550001111',
          'bio': null,
          'avatar_url': null,
          'is_active': true,
          'is_blocked': false,
          'is_online': true,
          'in_call': true,
        },
        'unread_count': 2,
        'is_pinned': false,
        'is_archived': false,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
        'last_activity_at': now.toIso8601String(),
        'last_message': {
          'id': 'msg-1',
          'sender_id': 'user-42',
          'body': 'See you at 5',
          'status': 'delivered',
          'created_at': now.toIso8601String(),
          'is_deleted': false,
        },
      };

      final summary = ConversationSummary.fromJson(json);

      expect(summary.participant.isOnline, isTrue);
      expect(summary.participant.inCall, isTrue);
      expect(summary.lastMessage, isNotNull);
      expect(summary.lastMessage!.body, 'See you at 5');
      expect(summary.lastMessage!.senderId, 'user-42');
      expect(summary.lastMessage!.status, 'delivered');
      expect(summary.lastMessage!.isDeleted, isFalse);
    });

    test('ConversationSummary tolerates an absent last message', () {
      final now = DateTime.now();
      final json = {
        'id': 'conv-1000',
        'participant': {
          'id': 'user-7',
          'name': 'Sam',
          'phone': '+15550002222',
          'bio': null,
          'avatar_url': null,
          'is_active': true,
          'is_blocked': false,
        },
        'unread_count': 0,
        'is_pinned': false,
        'is_archived': false,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
        'last_activity_at': now.toIso8601String(),
      };

      final summary = ConversationSummary.fromJson(json);
      expect(summary.lastMessage, isNull);
      expect(summary.participant.isOnline, isFalse);
      expect(summary.participant.inCall, isFalse);
    });
  });
}
