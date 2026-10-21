import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pulsechat/core/storage/offline_database.dart';
import 'package:pulsechat/core/storage/offline_database_connection.dart';

void main() {
  test(
    'pending outgoing message survives closing and reopening SQLite',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pulsechat-offline-',
      );
      final databaseFile = File(p.join(directory.path, 'offline.db'));
      final firstDatabase = OfflineDatabase.forTesting(
        NativeDatabase(databaseFile),
      );
      var firstDatabaseOpen = true;
      OfflineDatabase? reopenedDatabase;

      addTearDown(() async {
        if (firstDatabaseOpen) await firstDatabase.close();
        if (reopenedDatabase != null) await reopenedDatabase.close();
        await directory.delete(recursive: true);
      });

      await firstDatabase.enqueueOutgoingMessage(
        conversationId: 'conversation-1',
        senderId: 'user-1',
        clientMessageId: 'client-message-1',
        body: 'Persist me',
      );
      await firstDatabase.close();
      firstDatabaseOpen = false;

      reopenedDatabase = OfflineDatabase.forTesting(
        NativeDatabase(databaseFile),
      );
      final pending = await reopenedDatabase.fetchPendingOutgoingMessages();

      expect(pending, hasLength(1));
      expect(pending.single['conversation_id'], 'conversation-1');
      expect(pending.single['sender_id'], 'user-1');
      expect(pending.single['client_message_id'], 'client-message-1');
      expect(pending.single['body'], 'Persist me');
    },
  );

  test(
    'platform connection preserves cached messages and isolated outbox rows',
    () async {
      final database = OfflineDatabase.forTesting(
        createOfflineDatabaseConnection(),
      );
      addTearDown(database.close);

      final createdAt = DateTime.utc(2026, 10, 15).toIso8601String();
      await database.upsertCachedMessage({
        'id': 'message-1',
        'conversation_id': 'conversation-1',
        'sender_id': 'user-1',
        'client_message_id': 'client-1',
        'sequence': 1,
        'body': 'Original',
        'status': 'sent',
        'created_at': createdAt,
      });
      await database.upsertCachedMessage({
        'id': 'message-1',
        'conversation_id': 'conversation-1',
        'sender_id': 'user-1',
        'client_message_id': 'client-1',
        'sequence': 1,
        'body': 'Updated',
        'status': 'sent',
        'created_at': createdAt,
      });
      await database.upsertCachedMessage({
        'id': 'message-2',
        'conversation_id': 'conversation-2',
        'sender_id': 'user-2',
        'client_message_id': 'client-2',
        'sequence': 1,
        'body': 'Other conversation',
        'status': 'sent',
        'created_at': createdAt,
      });

      await database.enqueueOutgoingMessage(
        conversationId: 'conversation-1',
        senderId: 'user-1',
        clientMessageId: 'pending-1',
        body: 'Retry me',
      );
      await database.enqueueOutgoingMessage(
        conversationId: 'conversation-1',
        senderId: 'user-1',
        clientMessageId: 'pending-1',
        body: 'Retry me updated',
      );
      await database.enqueueOutgoingMessage(
        conversationId: 'conversation-2',
        senderId: 'user-2',
        clientMessageId: 'pending-2',
        body: 'Other account',
      );

      final cached = await database.cachedMessagesForConversation(
        'conversation-1',
      );
      final pending = await database.fetchPendingOutgoingMessages();

      expect(cached, hasLength(1));
      expect(cached.single['body'], 'Updated');
      expect(pending, hasLength(2));
      expect(pending.map((row) => row['sender_id']).toSet(), {
        'user-1',
        'user-2',
      });
      expect(
        pending.singleWhere((row) => row['sender_id'] == 'user-1')['body'],
        'Retry me updated',
      );
    },
  );
}
