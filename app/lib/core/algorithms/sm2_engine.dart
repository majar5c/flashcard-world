import 'dart:convert';
import 'dart:math' as math;

import 'spaced_repetition_engine.dart';

/// Internal SM-2 state serialized into `algorithmStateJson`.
class Sm2State {
  const Sm2State({
    required this.repetitions,
    required this.intervalDays,
    required this.easeFactor,
  });

  factory Sm2State.initial() =>
      const Sm2State(repetitions: 0, intervalDays: 0, easeFactor: 2.5);

  factory Sm2State.fromJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return Sm2State.initial();
      }
      final reps = decoded['repetitions'];
      final interval = decoded['intervalDays'];
      final ease = decoded['easeFactor'];
      return Sm2State(
        repetitions: reps is int && reps >= 0 ? reps : 0,
        intervalDays: interval is int && interval >= 0 ? interval : 0,
        easeFactor: ease is num ? math.max(1.3, ease.toDouble()) : 2.5,
      );
    } on FormatException {
      return Sm2State.initial();
    }
  }

  final int repetitions;
  final int intervalDays;
  final double easeFactor;

  String toJsonString() => jsonEncode(<String, Object>{
    'repetitions': repetitions,
    'intervalDays': intervalDays,
    'easeFactor': easeFactor,
  });
}

/// SuperMemo-2 (SM-2) spaced repetition engine.
class Sm2Engine implements SpacedRepetitionEngine {
  const Sm2Engine();

  static const String engineType = 'sm2';
  static const double minEaseFactor = 1.3;

  @override
  String get type => engineType;

  @override
  SchedulingState initialState(DateTime now) {
    final nowUtc = now.toUtc();
    return SchedulingState(
      algorithmType: type,
      dueAt: nowUtc,
      lastReviewedAt: null,
      algorithmStateJson: Sm2State.initial().toJsonString(),
    );
  }

  @override
  ReviewResult review(SchedulingState state, Rating rating, DateTime now) {
    final nowUtc = now.toUtc();
    // Lazily re-initialize if the card was previously scheduled by another engine.
    final current = state.algorithmType == type
        ? Sm2State.fromJson(state.algorithmStateJson)
        : Sm2State.initial();

    final quality = _qualityFor(rating);
    final updatedEase = math.max(
      minEaseFactor,
      current.easeFactor +
          (0.1 - (5 - quality) * (0.08 + (5 - quality) * 0.02)),
    );

    final int nextRepetitions;
    final int nextIntervalDays;

    if (rating == Rating.again) {
      nextRepetitions = 0;
      nextIntervalDays = 1;
    } else {
      nextRepetitions = current.repetitions + 1;
      nextIntervalDays = _computeIntervalDays(
        repetitions: nextRepetitions,
        previousIntervalDays: current.intervalDays,
        easeFactor: updatedEase,
        rating: rating,
      );
    }

    final nextDueAt = nowUtc.add(Duration(days: nextIntervalDays));
    final nextSm2 = Sm2State(
      repetitions: nextRepetitions,
      intervalDays: nextIntervalDays,
      easeFactor: updatedEase,
    );

    return ReviewResult(
      intervalDays: nextIntervalDays,
      nextState: SchedulingState(
        algorithmType: type,
        dueAt: nextDueAt,
        lastReviewedAt: nowUtc,
        algorithmStateJson: nextSm2.toJsonString(),
      ),
    );
  }

  static int _qualityFor(Rating rating) {
    return switch (rating) {
      Rating.again => 1,
      Rating.hard => 3,
      Rating.good => 4,
      Rating.easy => 5,
    };
  }

  static int _computeIntervalDays({
    required int repetitions,
    required int previousIntervalDays,
    required double easeFactor,
    required Rating rating,
  }) {
    if (repetitions == 1) {
      return rating == Rating.easy ? 4 : 1;
    }
    if (repetitions == 2) {
      return switch (rating) {
        Rating.hard => 3,
        Rating.good => 6,
        Rating.easy => 8,
        Rating.again => 1,
      };
    }

    final base = (previousIntervalDays * easeFactor).round();
    return switch (rating) {
      Rating.hard => math.max(
        previousIntervalDays + 1,
        (previousIntervalDays * 1.2).round(),
      ),
      Rating.good => math.max(previousIntervalDays + 1, base),
      Rating.easy => math.max(previousIntervalDays + 2, (base * 1.3).round()),
      Rating.again => 1,
    };
  }
}
