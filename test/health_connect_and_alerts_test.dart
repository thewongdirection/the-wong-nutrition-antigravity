import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/health_connect_service.dart';
import 'package:the_wong_nutrition/services/notification_service.dart';

void main() {
  group('FitnessGoalCalculator (Google Health Connect adaptation)', () {
    const sampleMetric = BodyMetric(
      id: 'hc_1',
      ownerId: 'uid_1',
      dateKey: '2026-12-22',
      weightKg: 72.0,
      bodyFatPct: 16.0,
      leanBodyMassKg: 60.5,
      bmi: 23.5,
      bmrKcal: 1680,
      heightCm: 175,
      activeCaloriesKcal: 520,
      steps: 10500,
      source: 'health_connect',
      recordedAt: '2026-12-22T04:00:00Z',
    );

    test('adapts daily & weekly targets based on body comp and fitness mode', () {
      final cut = FitnessGoalCalculator.adaptProfileFromMetric(
        current: UserProfile.defaults().copyWith(fitnessGoalMode: FitnessGoalMode.cut),
        metric: sampleMetric,
      );
      final bulk = FitnessGoalCalculator.adaptProfileFromMetric(
        current: UserProfile.defaults().copyWith(fitnessGoalMode: FitnessGoalMode.leanBulk),
        metric: sampleMetric,
      );

      expect(bulk.dailyCalorieGoal, greaterThan(cut.dailyCalorieGoal));
      expect(cut.weeklyCalorieGoal, cut.dailyCalorieGoal * 7);
      expect(cut.weeklyProteinGoal, cut.dailyProteinGoal * 7);
      expect(cut.dailyProteinGoal, greaterThanOrEqualTo(120));
      expect(cut.dailyWaterMlGoal, greaterThanOrEqualTo(2400));
    });
  });

  group('MacroAlertEvaluator (daily & weekly exceeded notifications)', () {
    final profile = UserProfile.defaults(ownerId: 'uid_1').copyWith(
      dailyCalorieGoal: 2000,
      dailyProteinGoal: 150,
      dailyCarbsGoal: 200,
      dailyFatGoal: 65,
      weeklyCalorieGoal: 14000,
      weeklyCarbsGoal: 1400,
      alertOnCaloriesExceeded: true,
      alertOnProteinExceeded: false,
      alertOnCarbsExceeded: true,
      alertOnFatExceeded: true,
      alertOnWeeklyExceeded: true,
      warningThresholdPct: 90,
    );

    test('triggers warning at >= 90% and exceeded above 100% for enabled macros only', () {
      final alerts = MacroAlertEvaluator.evaluate(
        ownerId: 'uid_1',
        dateKey: '2026-12-22',
        profile: profile,
        dailyTotals: const MacroTotals(
          calories: 2150, // exceeded
          proteinG: 200, // exceeded, but alert disabled
          carbsG: 185, // 92.5% -> warning
          fatG: 40, // ok
        ),
        weeklyTotals: const MacroTotals(
          calories: 14500, // weekly exceeded
          proteinG: 900,
          carbsG: 1100,
          fatG: 300,
        ),
        existingAlerts: const [],
      );

      expect(
        alerts.any((a) => a.scope == 'daily' && a.nutrient == 'calories' && a.severity == 'exceeded'),
        isTrue,
      );
      expect(
        alerts.any((a) => a.scope == 'daily' && a.nutrient == 'carbs' && a.severity == 'warning'),
        isTrue,
      );
      expect(
        alerts.any((a) => a.scope == 'weekly' && a.nutrient == 'calories' && a.severity == 'exceeded'),
        isTrue,
      );
      // Protein alerts disabled -> must not fire
      expect(alerts.any((a) => a.nutrient == 'protein'), isFalse);
    });

    test('deduplicates already-emitted alerts for the same day', () {
      final firstPass = MacroAlertEvaluator.evaluate(
        ownerId: 'uid_1',
        dateKey: '2026-12-22',
        profile: profile,
        dailyTotals: const MacroTotals(calories: 2300),
        weeklyTotals: const MacroTotals(calories: 2300),
        existingAlerts: const [],
      );
      expect(firstPass.length, 1);

      final secondPass = MacroAlertEvaluator.evaluate(
        ownerId: 'uid_1',
        dateKey: '2026-12-22',
        profile: profile,
        dailyTotals: const MacroTotals(calories: 2500),
        weeklyTotals: const MacroTotals(calories: 2500),
        existingAlerts: firstPass,
      );
      expect(secondPass, isEmpty);
    });

    test('produces owner-scoped alert IDs preventing multi-user collisions and deduplicates weekly alerts across days', () {
      final userA = MacroAlertEvaluator.evaluate(
        ownerId: 'uid_alice',
        dateKey: '2026-12-22',
        profile: profile,
        dailyTotals: const MacroTotals(calories: 2300),
        weeklyTotals: const MacroTotals(calories: 14500),
        existingAlerts: const [],
      );
      final userB = MacroAlertEvaluator.evaluate(
        ownerId: 'uid_bob',
        dateKey: '2026-12-22',
        profile: profile,
        dailyTotals: const MacroTotals(calories: 2300),
        weeklyTotals: const MacroTotals(calories: 14500),
        existingAlerts: const [],
      );
      expect(userA.first.id.startsWith('uid_alice_'), isTrue);
      expect(userB.first.id.startsWith('uid_bob_'), isTrue);
      expect(userA.first.id, isNot(userB.first.id));

      // Next day in same week should NOT re-fire weekly calorie alert
      final nextDay = MacroAlertEvaluator.evaluate(
        ownerId: 'uid_alice',
        dateKey: '2026-12-23',
        profile: profile,
        dailyTotals: const MacroTotals(calories: 1000),
        weeklyTotals: const MacroTotals(calories: 15500),
        existingAlerts: userA,
      );
      expect(nextDay.where((a) => a.scope == 'weekly'), isEmpty);
    });
  });
}
