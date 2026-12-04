/// User's self-assessment rating during card review.
enum Rating { again, hard, good, easy }

/// Algorithm-agnostic scheduling snapshot stored on each card.
class SchedulingState {
  const SchedulingState({
    required this.algorithmType,
    required this.dueAt,
    required this.lastReviewedAt,
    required this.algorithmStateJson,
  });

  final String algorithmType;
  final DateTime dueAt;
  final DateTime? lastReviewedAt;
  final String algorithmStateJson;
}

/// Output of a spaced repetition review calculation.
class ReviewResult {
  const ReviewResult({required this.nextState, required this.intervalDays});

  final SchedulingState nextState;
  final int intervalDays;
}

/// Interface for all spaced repetition engines (`sm2`, `fsrs`, `leitner`).
///
/// Implementations must be pure and deterministic: `now` is always injected,
/// and `DateTime.now()` must never be called inside an engine.
abstract interface class SpacedRepetitionEngine {
  String get type;
  SchedulingState initialState(DateTime now);
  ReviewResult review(SchedulingState state, Rating rating, DateTime now);
}
