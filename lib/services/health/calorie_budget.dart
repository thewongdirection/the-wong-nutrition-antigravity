/// One period's calorie arithmetic: what was eaten, what activity burned,
/// and what is left of the goal.
///
/// The rule, in plain words:
///
///  * The goal is never changed. It is shown as it is saved in the profile.
///  * When the goal is a plain figure, activity earns room to eat:
///    left = goal - eaten + burned.
///  * When the goal was worked out by "auto-adapt" from body measurements,
///    it already holds an allowance for activity (basal energy plus active
///    energy, see `FitnessGoalCalculator`). Adding burned again would count
///    the same activity twice, so there left = goal - eaten, and burned is
///    shown for information only.
///  * Burned that is missing, negative or not a number adds nothing.
///  * Eaten that is negative or not a number counts as nothing eaten, so
///    every figure here is always a finite number.
class CalorieBudget {
  const CalorieBudget._({
    required this.goal,
    required this.eaten,
    required this.burned,
    required this.credit,
  });

  factory CalorieBudget.of({
    required int goal,
    required double eaten,
    required double? burned,
    required bool goalIncludesActivity,
  }) {
    final usable = burned != null && burned.isFinite && burned > 0;
    return CalorieBudget._(
      goal: goal <= 0 ? fallbackGoal : goal,
      eaten: eaten.isFinite && eaten > 0 ? eaten : 0,
      burned: burned == null ? null : (usable ? burned : 0),
      credit: usable && !goalIncludesActivity ? burned : 0,
    );
  }

  /// Used when the profile holds no usable goal.
  static const int fallbackGoal = 2000;

  /// The goal as saved, in kcal.
  final int goal;

  final double eaten;

  /// Active energy for the period, or null when it is not available.
  final double? burned;

  /// The part of [burned] that adds room to eat: all of it, or nothing when
  /// the goal already includes activity.
  final double credit;

  /// Whether [burned] is shown without being added to [left].
  bool get burnedIsInformationOnly => (burned ?? 0) > 0 && credit == 0;

  /// What may be eaten in the period: the goal plus [credit].
  double get allowance => goal + credit;

  /// Negative once more was eaten than the allowance.
  double get left => allowance - eaten;

  bool get exceeded => eaten > allowance;

  /// Eaten as a share of the allowance; above 1 when over.
  double get ratio => eaten / allowance;
}
