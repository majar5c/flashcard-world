import 'package:drift/drift.dart';

/// Local Drift table for flashcard decks.
class Decks extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Local Drift table for flashcards, indexed by (deckId, dueAt) for study queues.
@DataClassName('Flashcard')
@TableIndex(name: 'cards_deck_due', columns: {#deckId, #dueAt})
class Cards extends Table {
  TextColumn get id => text()();
  TextColumn get deckId => text()();
  TextColumn get front => text()();
  TextColumn get back => text()();
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();
  IntColumn get dueAt => integer()();
  IntColumn get lastReviewedAt => integer().nullable()();
  TextColumn get algorithmType => text()();
  TextColumn get algorithmStateJson => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();
  BoolColumn get isConflictBackup =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Key-value sync metadata stored inside the Drift DB so the cursor never
/// outlives the data it describes.
class SyncState extends Table {
  @override
  String get tableName => 'sync_state';

  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}
