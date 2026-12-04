import 'package:drift/native.dart';
import 'package:flashcard_flutter/core/algorithms/sm2_engine.dart';
import 'package:flashcard_flutter/core/algorithms/spaced_repetition_engine.dart';
import 'package:flashcard_flutter/core/database/app_database.dart';
import 'package:flashcard_flutter/features/decks/data/deck_repository.dart';
import 'package:flashcard_flutter/features/flashcards/data/card_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late DateTime now;
  late DeckRepository deckRepo;
  late CardRepository cardRepo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    now = DateTime.utc(2026, 12, 4, 12, 0);
    deckRepo = DeckRepository(db: db, clock: () => now);
    cardRepo = CardRepository(
      db: db,
      engine: const Sm2Engine(),
      clock: () => now,
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('DeckRepository & CardRepository', () {
    test(
      'createDeck sets UUID, UTC ms timestamps, and isDirty = true',
      () async {
        final deckId = await deckRepo.createDeck(
          name: 'Linear Algebra',
          description: 'Eigenvalues and SVD',
        );
        expect(deckId, isNotEmpty);

        final rows = await db.select(db.decks).get();
        expect(rows, hasLength(1));
        expect(rows.first.name, 'Linear Algebra');
        expect(rows.first.createdAt, now.millisecondsSinceEpoch);
        expect(rows.first.updatedAt, now.millisecondsSinceEpoch);
        expect(rows.first.deletedAt, isNull);
        expect(rows.first.isDirty, isTrue);
      },
    );

    test(
      'softDeleteDeck cascades to cards in one transaction with same timestamp',
      () async {
        final deckId = await deckRepo.createDeck(name: 'Biology');
        final cardId1 = await cardRepo.createCard(
          deckId: deckId,
          front: 'ATP',
          back: 'Adenosine triphosphate',
        );
        final cardId2 = await cardRepo.createCard(
          deckId: deckId,
          front: 'DNA',
          back: 'Deoxyribonucleic acid',
        );

        now = now.add(const Duration(minutes: 5));
        await deckRepo.softDeleteDeck(deckId);

        final deckRow = await (db.select(
          db.decks,
        )..where((t) => t.id.equals(deckId))).getSingle();
        final cardRows = await db.select(db.cards).get();

        expect(deckRow.deletedAt, now.millisecondsSinceEpoch);
        expect(deckRow.isDirty, isTrue);
        expect(cardRows.map((c) => c.id), containsAll([cardId1, cardId2]));
        for (final card in cardRows) {
          expect(card.deletedAt, now.millisecondsSinceEpoch);
          expect(card.isDirty, isTrue);
        }
      },
    );

    test('card validation enforces front, back, and tag limits', () async {
      final deckId = await deckRepo.createDeck(name: 'Test');

      expect(
        () => cardRepo.createCard(deckId: deckId, front: '   ', back: 'x'),
        throwsArgumentError,
      );
      expect(
        () => cardRepo.createCard(
          deckId: deckId,
          front: 'a' * (CardLimits.maxFrontLength + 1),
          back: 'x',
        ),
        throwsArgumentError,
      );
      expect(
        () => cardRepo.createCard(
          deckId: deckId,
          front: 'q',
          back: 'a',
          tags: List.generate(CardLimits.maxTags + 1, (i) => 't$i'),
        ),
        throwsArgumentError,
      );
      expect(
        () => cardRepo.createCard(
          deckId: deckId,
          front: 'q',
          back: 'a',
          tags: ['a' * (CardLimits.maxTagLength + 1)],
        ),
        throwsArgumentError,
      );
    });

    test(
      'reviewCard updates scheduling and removes card from due queue',
      () async {
        final deckId = await deckRepo.createDeck(name: 'Algorithms');
        final cardId = await cardRepo.createCard(
          deckId: deckId,
          front: 'Binary search complexity',
          back: r'$O(\log n)$',
          tags: ['algorithms', 'complexity'],
        );

        final dueBefore = await cardRepo
            .watchDueCardsForDeck(deckId, now)
            .first;
        expect(dueBefore, hasLength(1));

        now = now.add(const Duration(minutes: 1));
        final result = await cardRepo.reviewCard(
          cardId: cardId,
          rating: Rating.good,
        );
        expect(result.intervalDays, 1);

        final dueAfter = await cardRepo.watchDueCardsForDeck(deckId, now).first;
        expect(dueAfter, isEmpty);

        final updated = await cardRepo.getCardById(cardId);
        expect(updated, isNotNull);
        expect(updated!.isDirty, isTrue);
        expect(
          updated.dueAt,
          now.add(const Duration(days: 1)).millisecondsSinceEpoch,
        );
      },
    );
  });
}
