import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../algorithms/sm2_engine.dart';
import '../algorithms/spaced_repetition_engine.dart';
import 'app_database.dart';

part 'database_provider.g.dart';

/// Provides the singleton [AppDatabase] instance and closes it on dispose.
@Riverpod(keepAlive: true)
AppDatabase appDatabase(Ref ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
}

/// Provides the active [SpacedRepetitionEngine] (SM-2 for MVP).
@Riverpod(keepAlive: true)
SpacedRepetitionEngine spacedRepetitionEngine(Ref ref) {
  return const Sm2Engine();
}

/// Injectable UTC clock for repositories and controllers.
@Riverpod(keepAlive: true)
DateTime Function() utcClock(Ref ref) {
  return () => DateTime.now().toUtc();
}
