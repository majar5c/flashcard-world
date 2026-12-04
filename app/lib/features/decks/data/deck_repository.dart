import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';

part 'deck_repository.g.dart';

/// Repository for local CRUD operations on [Decks].
class DeckRepository {
  DeckRepository({
    required this._db,
    required this._clock,
    this._uuid = const Uuid(),
  });

  final AppDatabase _db;
  final DateTime Function() _clock;
  final Uuid _uuid;

  /// Watches all non-deleted decks ordered by name.
  Stream<List<Deck>> watchDecks() {
    return (_db.select(_db.decks)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .watch();
  }

  /// Watches a single non-deleted deck by [id].
  Stream<Deck?> watchDeck(String id) {
    return (_db.select(_db.decks)
          ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
        .watchSingleOrNull();
  }

  /// Creates a new deck with a client-generated UUID v4 and `isDirty = true`.
  Future<String> createDeck({required String name, String? description}) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Deck name cannot be empty.');
    }
    final trimmedDescription = description?.trim();
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    final id = _uuid.v4();

    await _db
        .into(_db.decks)
        .insert(
          DecksCompanion.insert(
            id: id,
            name: trimmedName,
            description: Value(
              trimmedDescription != null && trimmedDescription.isNotEmpty
                  ? trimmedDescription
                  : null,
            ),
            createdAt: nowMs,
            updatedAt: nowMs,
            isDirty: const Value(true),
          ),
        );
    return id;
  }

  /// Updates an existing deck and marks it dirty.
  Future<void> updateDeck({
    required String id,
    required String name,
    String? description,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Deck name cannot be empty.');
    }
    final trimmedDescription = description?.trim();
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;

    await (_db.update(_db.decks)..where((t) => t.id.equals(id))).write(
      DecksCompanion(
        name: Value(trimmedName),
        description: Value(
          trimmedDescription != null && trimmedDescription.isNotEmpty
              ? trimmedDescription
              : null,
        ),
        updatedAt: Value(nowMs),
        isDirty: const Value(true),
      ),
    );
  }

  /// Soft-deletes a deck and all of its non-deleted cards in one transaction,
  /// using the same `deletedAt` timestamp and marking all rows dirty.
  Future<void> softDeleteDeck(String id) async {
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;

    await _db.transaction(() async {
      await (_db.update(
        _db.decks,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
        DecksCompanion(
          updatedAt: Value(nowMs),
          deletedAt: Value(nowMs),
          isDirty: const Value(true),
        ),
      );

      await (_db.update(
        _db.cards,
      )..where((t) => t.deckId.equals(id) & t.deletedAt.isNull())).write(
        CardsCompanion(
          updatedAt: Value(nowMs),
          deletedAt: Value(nowMs),
          isDirty: const Value(true),
        ),
      );
    });
  }
}

@Riverpod(keepAlive: true)
DeckRepository deckRepository(Ref ref) {
  return DeckRepository(
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(utcClockProvider),
  );
}

final decksStreamProvider = StreamProvider.autoDispose<List<Deck>>((ref) {
  return ref.watch(deckRepositoryProvider).watchDecks();
});

final deckStreamProvider = StreamProvider.autoDispose.family<Deck?, String>((
  ref,
  deckId,
) {
  return ref.watch(deckRepositoryProvider).watchDeck(deckId);
});
