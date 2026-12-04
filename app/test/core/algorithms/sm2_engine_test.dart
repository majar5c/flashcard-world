import 'package:flashcard_flutter/core/algorithms/sm2_engine.dart';
import 'package:flashcard_flutter/core/algorithms/spaced_repetition_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const engine = Sm2Engine();
  final t0 = DateTime.utc(2026, 12, 4, 10, 0);

  group('Sm2Engine', () {
    test('initialState uses injected UTC clock', () {
      final state = engine.initialState(DateTime(2026, 12, 4, 10, 0));
      expect(state.algorithmType, 'sm2');
      expect(state.lastReviewedAt, isNull);
      expect(state.dueAt.isUtc, isTrue);

      final parsed = Sm2State.fromJson(state.algorithmStateJson);
      expect(parsed.repetitions, 0);
      expect(parsed.intervalDays, 0);
      expect(parsed.easeFactor, 2.5);
    });

    test('good rating progression: 1d -> 6d -> ease-scaled', () {
      final s0 = engine.initialState(t0);

      final r1 = engine.review(s0, Rating.good, t0);
      expect(r1.intervalDays, 1);
      expect(r1.nextState.dueAt, t0.add(const Duration(days: 1)));
      expect(r1.nextState.lastReviewedAt, t0);

      final t1 = r1.nextState.dueAt;
      final r2 = engine.review(r1.nextState, Rating.good, t1);
      expect(r2.intervalDays, 6);
      expect(r2.nextState.dueAt, t1.add(const Duration(days: 6)));

      final t2 = r2.nextState.dueAt;
      final r3 = engine.review(r2.nextState, Rating.good, t2);
      expect(r3.intervalDays, 15);
      expect(r3.nextState.dueAt, t2.add(const Duration(days: 15)));
    });

    test('easy rating gives longer initial interval and increases ease', () {
      final s0 = engine.initialState(t0);
      final r1 = engine.review(s0, Rating.easy, t0);

      expect(r1.intervalDays, 4);
      final sm2 = Sm2State.fromJson(r1.nextState.algorithmStateJson);
      expect(sm2.repetitions, 1);
      expect(sm2.easeFactor, closeTo(2.6, 0.0001));
    });

    test('again rating resets repetitions to 0 and schedules 1 day', () {
      final s0 = engine.initialState(t0);
      final r1 = engine.review(s0, Rating.good, t0);
      final r2 = engine.review(r1.nextState, Rating.good, t0);

      final lapse = engine.review(r2.nextState, Rating.again, t0);
      expect(lapse.intervalDays, 1);
      final sm2 = Sm2State.fromJson(lapse.nextState.algorithmStateJson);
      expect(sm2.repetitions, 0);
      expect(sm2.intervalDays, 1);
    });

    test('easeFactor never drops below 1.3', () {
      var state = engine.initialState(t0);
      for (var i = 0; i < 20; i++) {
        state = engine.review(state, Rating.again, t0).nextState;
      }
      final sm2 = Sm2State.fromJson(state.algorithmStateJson);
      expect(sm2.easeFactor, 1.3);
    });

    test('lazily re-initializes state from another algorithmType', () {
      final foreign = SchedulingState(
        algorithmType: 'fsrs',
        dueAt: t0,
        lastReviewedAt: t0.subtract(const Duration(days: 3)),
        algorithmStateJson: '{"stability": 12.4}',
      );

      final result = engine.review(foreign, Rating.good, t0);
      expect(result.nextState.algorithmType, 'sm2');
      expect(result.intervalDays, 1);
      final sm2 = Sm2State.fromJson(result.nextState.algorithmStateJson);
      expect(sm2.repetitions, 1);
    });
  });
}
