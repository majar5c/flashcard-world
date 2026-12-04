import 'dart:async';

import 'package:drift/native.dart';
import 'package:flashcard_flutter/core/algorithms/sm2_engine.dart';
import 'package:flashcard_flutter/core/algorithms/spaced_repetition_engine.dart';
import 'package:flashcard_flutter/core/database/app_database.dart';
import 'package:flashcard_flutter/features/flashcards/data/card_repository.dart';
import 'package:flashcard_flutter/features/flashcards/presentation/review_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeCardRepository extends CardRepository {
  _FakeCardRepository({required this.onReview})
    : super(
        db: AppDatabase.forTesting(NativeDatabase.memory()),
        engine: const Sm2Engine(),
        clock: () => DateTime.utc(2026, 12, 4, 12, 0),
      );

  final Future<ReviewResult> Function(String cardId, Rating rating) onReview;

  @override
  Future<ReviewResult> reviewCard({
    required String cardId,
    required Rating rating,
  }) {
    return onReview(cardId, rating);
  }
}

void main() {
  testWidgets(
    'ReviewScreen renders front literally, blocks remote images, and advances on rating',
    (tester) async {
      final now = DateTime.utc(2026, 12, 4, 12, 0);
      final nowMs = now.millisecondsSinceEpoch;
      const deckId = 'deck-1';

      final sampleCard = Flashcard(
        id: 'card-1',
        deckId: deckId,
        front: '*args <div>literal</div>',
        back: 'Positional varargs\n\n![diagram](https://example.com/pic.png)',
        tagsJson: '["python"]',
        dueAt: nowMs,
        lastReviewedAt: null,
        algorithmType: 'sm2',
        algorithmStateJson:
            '{"repetitions":0,"intervalDays":0,"easeFactor":2.5}',
        createdAt: nowMs,
        updatedAt: nowMs,
        deletedAt: null,
        isDirty: true,
        isConflictBackup: false,
      );

      final dueController = StreamController<List<Flashcard>>();
      addTearDown(dueController.close);

      final reviewedRatings = <(String, Rating)>[];
      final fakeRepo = _FakeCardRepository(
        onReview: (cardId, rating) async {
          reviewedRatings.add((cardId, rating));
          dueController.add(const []);
          return ReviewResult(
            intervalDays: 1,
            nextState: const Sm2Engine().initialState(now),
          );
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardRepositoryProvider.overrideWithValue(fakeRepo),
            dueCardsForDeckStreamProvider(deckId)
                .overrideWith((ref) => dueController.stream),
          ],
          child: const MaterialApp(home: ReviewScreen(deckId: deckId)),
        ),
      );

      dueController.add([sampleCard]);
      await tester.pumpAndSettle();

      expect(find.text('*args <div>literal</div>'), findsOneWidget);
      expect(find.text('Show Answer'), findsOneWidget);
      expect(find.text('Positional varargs'), findsNothing);

      await tester.tap(find.text('Show Answer'));
      await tester.pumpAndSettle();

      expect(
        find.text('Positional varargs', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('[Image: diagram]'), findsOneWidget);
      expect(find.text('Good'), findsOneWidget);

      await tester.tap(find.text('Good'));
      await tester.pumpAndSettle();

      expect(reviewedRatings, [('card-1', Rating.good)]);
      expect(find.text('All caught up!'), findsOneWidget);
    },
  );
}
