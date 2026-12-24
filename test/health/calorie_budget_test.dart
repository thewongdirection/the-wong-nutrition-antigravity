import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/health/calorie_budget.dart';

/// Sample figures only.
void main() {
  CalorieBudget budget({
    int goal = 2000,
    double eaten = 1200,
    double? burned = 300,
    bool goalIncludesActivity = false,
  }) =>
      CalorieBudget.of(
        goal: goal,
        eaten: eaten,
        burned: burned,
        goalIncludesActivity: goalIncludesActivity,
      );

  group('a plain goal', () {
    test('left is goal minus eaten plus burned', () {
      final b = budget();
      expect(b.left, 1100);
      expect(b.credit, 300);
      expect(b.allowance, 2300);
      expect(b.exceeded, isFalse);
      expect(b.burnedIsInformationOnly, isFalse);
    });

    test('the goal itself is never changed by what was burned', () {
      expect(budget(burned: 0).goal, 2000);
      expect(budget(burned: 900).goal, 2000);
    });

    test('burned makes room: eating past the goal but within it is not over', () {
      final b = budget(eaten: 2200, burned: 300);
      expect(b.exceeded, isFalse);
      expect(b.left, 100);
      expect(b.ratio, closeTo(2200 / 2300, 1e-9));
    });

    test('eating exactly the allowance is not over; one more kcal is', () {
      expect(budget(eaten: 2300).exceeded, isFalse);
      expect(budget(eaten: 2300).left, 0);
      final over = budget(eaten: 2301);
      expect(over.exceeded, isTrue);
      expect(over.left, -1);
    });

    test('with nothing burned it is the old sum: goal minus eaten', () {
      final b = budget(burned: 0);
      expect(b.left, 800);
      expect(b.allowance, 2000);
    });
  });

  group('a goal that auto-adapt built from activity', () {
    test('burned is shown but not added a second time', () {
      final b = budget(goalIncludesActivity: true);
      expect(b.burned, 300);
      expect(b.credit, 0);
      expect(b.left, 800);
      expect(b.allowance, 2000);
      expect(b.burnedIsInformationOnly, isTrue);
    });

    test('over is judged against the goal alone', () {
      expect(budget(eaten: 2100, goalIncludesActivity: true).exceeded, isTrue);
    });

    test('with nothing burned there is nothing to explain', () {
      expect(budget(burned: 0, goalIncludesActivity: true).burnedIsInformationOnly, isFalse);
      expect(budget(burned: null, goalIncludesActivity: true).burnedIsInformationOnly, isFalse);
    });
  });

  group('burned that cannot be used', () {
    test('not available stays not available and adds nothing', () {
      final b = budget(burned: null);
      expect(b.burned, isNull);
      expect(b.credit, 0);
      expect(b.left, 800);
    });

    test('negative or not a number counts as zero', () {
      for (final bad in [-50.0, double.nan, double.infinity, double.negativeInfinity]) {
        final b = budget(burned: bad);
        expect(b.burned, 0, reason: '$bad');
        expect(b.credit, 0, reason: '$bad');
        expect(b.left, 800, reason: '$bad');
      }
    });
  });

  group('the goal', () {
    test('a missing goal falls back to 2,000 as the ring always has', () {
      expect(budget(goal: 0).goal, CalorieBudget.fallbackGoal);
      expect(budget(goal: -10).goal, CalorieBudget.fallbackGoal);
      expect(budget(goal: 0, eaten: 0, burned: 0).ratio, 0);
    });

    test('a week uses the same rule with weekly figures', () {
      final b = budget(goal: 14000, eaten: 9000, burned: 1500);
      expect(b.left, 6500);
    });
  });
}
