import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/algorithms/spaced_repetition_engine.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';

part 'card_repository.g.dart';

/// Domain validation limits from `docs/data-models.md`.
class CardLimits {
  static const int maxFrontLength = 2000;
  static const int maxBackLength = 50000;
  static const int maxTags = 20;
  static const int maxTagLength = 40;
}

/// Decodes a `tagsJson` column safely into a list of strings.
List<String> decodeTagsJson(String tagsJson) {
  try {
    final decoded = jsonDecode(tagsJson);
    if (decoded is! List) return const [];
    return decoded.whereType<String>().toList(growable: false);
  } on FormatException {
    return const [];
  }
}

/// Repository for local CRUD and review operations on [Cards].
class CardRepository {
  CardRepository({
    required this._db,
    required this._engine,
    required this._clock,
    this._uuid = const Uuid(),
  });

  final AppDatabase _db;
  final SpacedRepetitionEngine _engine;
  final DateTime Function() _clock;
  final Uuid _uuid;

  /// Watches all non-deleted cards in [deckId], newest first.
  Stream<List<Flashcard>> watchCardsForDeck(String deckId) {
    return (_db.select(_db.cards)
          ..where((t) => t.deckId.equals(deckId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch();
  }

  /// Watches non-deleted cards in [deckId] that are due at or before [now].
  Stream<List<Flashcard>> watchDueCardsForDeck(String deckId, DateTime now) {
    final nowMs = now.toUtc().millisecondsSinceEpoch;
    return (_db.select(_db.cards)
          ..where(
            (t) =>
                t.deckId.equals(deckId) &
                t.deletedAt.isNull() &
                t.dueAt.isSmallerOrEqualValue(nowMs),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.dueAt)]))
        .watch();
  }

  /// Watches the count of due cards in [deckId] at or before [now].
  Stream<int> watchDueCountForDeck(String deckId, DateTime now) {
    return watchDueCardsForDeck(deckId, now).map((cards) => cards.length);
  }

  /// Fetches a single non-deleted card by [id].
  Future<Flashcard?> getCardById(String id) {
    return (_db.select(
      _db.cards,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
  }

  /// Creates a new card with client-generated UUID v4 and initial SRS state.
  Future<String> createCard({
    required String deckId,
    required String front,
    required String back,
    List<String> tags = const [],
  }) async {
    _validateCardFields(front: front, back: back, tags: tags);
    final now = _clock().toUtc();
    final nowMs = now.millisecondsSinceEpoch;
    final initial = _engine.initialState(now);
    final id = _uuid.v4();

    await _db
        .into(_db.cards)
        .insert(
          CardsCompanion.insert(
            id: id,
            deckId: deckId,
            front: front,
            back: back,
            tagsJson: Value(jsonEncode(_normalizeTags(tags))),
            dueAt: initial.dueAt.millisecondsSinceEpoch,
            lastReviewedAt: Value(
              initial.lastReviewedAt?.millisecondsSinceEpoch,
            ),
            algorithmType: initial.algorithmType,
            algorithmStateJson: initial.algorithmStateJson,
            createdAt: nowMs,
            updatedAt: nowMs,
            isDirty: const Value(true),
          ),
        );
    return id;
  }

  /// Updates a card's content fields and marks it dirty.
  Future<void> updateCard({
    required String id,
    required String front,
    required String back,
    List<String> tags = const [],
  }) async {
    _validateCardFields(front: front, back: back, tags: tags);
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;

    await (_db.update(_db.cards)..where((t) => t.id.equals(id))).write(
      CardsCompanion(
        front: Value(front),
        back: Value(back),
        tagsJson: Value(jsonEncode(_normalizeTags(tags))),
        updatedAt: Value(nowMs),
        isDirty: const Value(true),
      ),
    );
  }

  /// Soft-deletes a card and marks it dirty.
  Future<void> softDeleteCard(String id) async {
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;

    await (_db.update(
      _db.cards,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
      CardsCompanion(
        updatedAt: Value(nowMs),
        deletedAt: Value(nowMs),
        isDirty: const Value(true),
      ),
    );
  }

  /// Applies a spaced repetition review to [cardId] and marks it dirty.
  Future<ReviewResult> reviewCard({
    required String cardId,
    required Rating rating,
  }) async {
    final card = await getCardById(cardId);
    if (card == null) {
      throw StateError('Card $cardId not found or deleted.');
    }

    final now = _clock().toUtc();
    final currentState = SchedulingState(
      algorithmType: card.algorithmType,
      dueAt: DateTime.fromMillisecondsSinceEpoch(card.dueAt, isUtc: true),
      lastReviewedAt: card.lastReviewedAt != null
          ? DateTime.fromMillisecondsSinceEpoch(
              card.lastReviewedAt!,
              isUtc: true,
            )
          : null,
      algorithmStateJson: card.algorithmStateJson,
    );

    final result = _engine.review(currentState, rating, now);
    final next = result.nextState;

    await (_db.update(_db.cards)..where((t) => t.id.equals(cardId))).write(
      CardsCompanion(
        dueAt: Value(next.dueAt.millisecondsSinceEpoch),
        lastReviewedAt: Value(next.lastReviewedAt?.millisecondsSinceEpoch),
        algorithmType: Value(next.algorithmType),
        algorithmStateJson: Value(next.algorithmStateJson),
        updatedAt: Value(now.millisecondsSinceEpoch),
        isDirty: const Value(true),
      ),
    );

    return result;
  }

  static List<String> _normalizeTags(List<String> tags) {
    return tags
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
  }

  static void _validateCardFields({
    required String front,
    required String back,
    required List<String> tags,
  }) {
    if (front.trim().isEmpty) {
      throw ArgumentError.value(front, 'front', 'Card front cannot be empty.');
    }
    if (front.length > CardLimits.maxFrontLength) {
      throw ArgumentError.value(
        front,
        'front',
        'Card front exceeds ${CardLimits.maxFrontLength} characters.',
      );
    }
    if (back.length > CardLimits.maxBackLength) {
      throw ArgumentError.value(
        back,
        'back',
        'Card back exceeds ${CardLimits.maxBackLength} characters.',
      );
    }
    final normalized = _normalizeTags(tags);
    if (normalized.length > CardLimits.maxTags) {
      throw ArgumentError.value(
        tags,
        'tags',
        'Cannot have more than ${CardLimits.maxTags} tags.',
      );
    }
    for (final tag in normalized) {
      if (tag.length > CardLimits.maxTagLength) {
        throw ArgumentError.value(
          tag,
          'tags',
          'Tag exceeds ${CardLimits.maxTagLength} characters.',
        );
      }
    }
  }
}

@Riverpod(keepAlive: true)
CardRepository cardRepository(Ref ref) {
  return CardRepository(
    db: ref.watch(appDatabaseProvider),
    engine: ref.watch(spacedRepetitionEngineProvider),
    clock: ref.watch(utcClockProvider),
  );
}

final cardsForDeckStreamProvider = StreamProvider.autoDispose
    .family<List<Flashcard>, String>((ref, deckId) {
      return ref.watch(cardRepositoryProvider).watchCardsForDeck(deckId);
    });

final dueCardsForDeckStreamProvider = StreamProvider.autoDispose
    .family<List<Flashcard>, String>((ref, deckId) {
      final now = ref.watch(utcClockProvider)();
      return ref
          .watch(cardRepositoryProvider)
          .watchDueCardsForDeck(deckId, now);
    });

final dueCountForDeckStreamProvider = StreamProvider.autoDispose
    .family<int, String>((ref, deckId) {
      final now = ref.watch(utcClockProvider)();
      return ref
          .watch(cardRepositoryProvider)
          .watchDueCountForDeck(deckId, now);
    });
