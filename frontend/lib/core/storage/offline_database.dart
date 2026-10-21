import 'package:drift/drift.dart';

import 'offline_database_connection.dart';

part 'offline_database.g.dart';

class LocalMessages extends Table {
  TextColumn get id => text()();
  TextColumn get conversationId => text()();
  TextColumn get senderId => text()();
  TextColumn get clientMessageId => text()();
  IntColumn get sequence => integer()();
  TextColumn get body => text()();
  TextColumn get status => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get deliveredAt => dateTime().nullable()();
  DateTimeColumn get readAt => dateTime().nullable()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class PendingOutgoingMessages extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get conversationId => text()();
  TextColumn get senderId => text()();
  TextColumn get clientMessageId => text().unique()();
  TextColumn get body => text()();
  DateTimeColumn get createdAt => dateTime()();
}

@DriftDatabase(tables: [LocalMessages, PendingOutgoingMessages])
class OfflineDatabase extends _$OfflineDatabase {
  static OfflineDatabase? _instance;

  factory OfflineDatabase() => _instance ??= OfflineDatabase._internal();

  OfflineDatabase._internal() : super(createOfflineDatabaseConnection());

  OfflineDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 1;

  Future<void> upsertCachedMessage(Map<String, dynamic> message) async {
    final row = LocalMessagesCompanion(
      id: Value(message['id'] as String),
      conversationId: Value(message['conversation_id'] as String),
      senderId: Value(message['sender_id'] as String),
      clientMessageId: Value(message['client_message_id'] as String),
      sequence: Value(message['sequence'] as int),
      body: Value(message['body'] as String),
      status: Value(message['status'] as String? ?? 'sent'),
      createdAt: Value(DateTime.parse(message['created_at'] as String)),
      deliveredAt: Value(
        message['delivered_at'] != null
            ? DateTime.parse(message['delivered_at'] as String)
            : null,
      ),
      readAt: Value(
        message['read_at'] != null
            ? DateTime.parse(message['read_at'] as String)
            : null,
      ),
      isDeleted: Value(message['is_deleted'] as bool? ?? false),
      deletedAt: Value(
        message['deleted_at'] != null
            ? DateTime.parse(message['deleted_at'] as String)
            : null,
      ),
    );

    await into(localMessages).insertOnConflictUpdate(row);
  }

  Future<List<Map<String, dynamic>>> cachedMessagesForConversation(
    String conversationId,
  ) async {
    final rows = await (select(
      localMessages,
    )..where((tbl) => tbl.conversationId.equals(conversationId))).get();
    return rows
        .map(
          (row) => {
            'id': row.id,
            'conversation_id': row.conversationId,
            'sender_id': row.senderId,
            'client_message_id': row.clientMessageId,
            'sequence': row.sequence,
            'body': row.body,
            'status': row.status,
            'created_at': row.createdAt.toUtc().toIso8601String(),
            'delivered_at': row.deliveredAt?.toUtc().toIso8601String(),
            'read_at': row.readAt?.toUtc().toIso8601String(),
            'is_deleted': row.isDeleted,
            'deleted_at': row.deletedAt?.toUtc().toIso8601String(),
          },
        )
        .toList();
  }

  /// Removes this conversation's cached history ("Clear chat").
  ///
  /// Only local rows are touched: the server keeps the shared messages and the
  /// per-participant clear watermark hides them for this account only.
  Future<void> deleteCachedMessages(String conversationId) async {
    await (delete(
      localMessages,
    )..where((tbl) => tbl.conversationId.equals(conversationId))).go();
  }

  /// Removes unsent messages for a conversation that was just cleared.
  ///
  /// Replaying the outbox after a clear would make pre-clear messages
  /// reappear, so queued rows for that conversation are discarded too.
  Future<void> deletePendingOutgoingMessages(String conversationId) async {
    await (delete(
      pendingOutgoingMessages,
    )..where((tbl) => tbl.conversationId.equals(conversationId))).go();
  }

  Future<void> enqueueOutgoingMessage({
    required String conversationId,
    required String senderId,
    required String clientMessageId,
    required String body,
  }) async {
    await into(pendingOutgoingMessages).insert(
      PendingOutgoingMessagesCompanion(
        conversationId: Value(conversationId),
        senderId: Value(senderId),
        clientMessageId: Value(clientMessageId),
        body: Value(body),
        createdAt: Value(DateTime.now().toUtc()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Future<List<Map<String, dynamic>>> fetchPendingOutgoingMessages() async {
    final rows = await select(pendingOutgoingMessages).get();
    return rows
        .map(
          (row) => {
            'conversation_id': row.conversationId,
            'sender_id': row.senderId,
            'client_message_id': row.clientMessageId,
            'body': row.body,
            'created_at': row.createdAt.toUtc().toIso8601String(),
          },
        )
        .toList();
  }

  Future<void> removePendingOutgoingMessage(String clientMessageId) async {
    await (delete(
      pendingOutgoingMessages,
    )..where((tbl) => tbl.clientMessageId.equals(clientMessageId))).go();
  }
}
