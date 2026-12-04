import 'package:drift/drift.dart';

import 'connection/connection.dart';
import 'tables.dart';

part 'app_database.g.dart';

/// Local SQLite database managed by Drift.
@DriftDatabase(tables: [Decks, Cards, SyncState])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(openConnection());

  /// In-memory or custom executor constructor for tests.
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
    },
  );
}
