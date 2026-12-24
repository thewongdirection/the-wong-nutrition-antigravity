// MacroAlertEvaluator: the alert pipeline in docs/ARCHITECTURE.md section 5.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/notification_service.dart';

UserProfile _profile({
  int kcal = 2000,
  int protein = 100,
  int carbs = 200,
  int fat = 50,
  int warningPct = 90,
  bool calories = true,
  bool proteinOn = true,
  bool carbsOn = true,
  bool fatOn = true,
  bool weekly = true,
}) => UserProfile.defaults().copyWith(
  dailyCalorieGoal: kcal,
  dailyProteinGoal: protein,
  dailyCarbsGoal: carbs,
  dailyFatGoal: fat,
  weeklyCalorieGoal: kcal * 7,
  weeklyProteinGoal: protein * 7,
  weeklyCarbsGoal: carbs * 7,
  weeklyFatGoal: fat * 7,
  warningThresholdPct: warningPct,
  alertOnCaloriesExceeded: calories,
  alertOnProteinExceeded: proteinOn,
  alertOnCarbsExceeded: carbsOn,
  alertOnFatExceeded: fatOn,
  alertOnWeeklyExceeded: weekly,
);

List<MacroAlert> _evaluate({
  UserProfile? profile,
  MacroTotals daily = const MacroTotals(),
  MacroTotals weekly = const MacroTotals(),
  String owner = 'u1',
  String dateKey = '2026-03-11', // a Wednesday
  List<MacroAlert> existing = const [],
}) => MacroAlertEvaluator.evaluate(
  ownerId: owner,
  dateKey: dateKey,
  profile: profile ?? _profile(),
  dailyTotals: daily,
  weeklyTotals: weekly,
  existingAlerts: existing,
);

void main() {
  group('thresholds', () {
    test('nothing eaten raises nothing', () {
      expect(_evaluate(), isEmpty);
    });

    test('just under the warning threshold raises nothing', () {
      expect(_evaluate(daily: const MacroTotals(calories: 1799.9)), isEmpty);
    });

    test('exactly at the warning threshold raises a warning', () {
      final alerts = _evaluate(daily: const MacroTotals(calories: 1800));
      expect(alerts, hasLength(1));
      expect(alerts.single.severity, 'warning');
      expect(alerts.single.scope, 'daily');
      expect(alerts.single.nutrient, 'calories');
    });

    test('exactly at the goal is still a warning, not exceeded', () {
      final alerts = _evaluate(daily: const MacroTotals(calories: 2000));
      expect(alerts.single.severity, 'warning');
    });

    test('anything over the goal is exceeded', () {
      final alerts = _evaluate(daily: const MacroTotals(calories: 2000.5));
      expect(alerts.single.severity, 'exceeded');
    });

    test('a 100% threshold gives no early warning, only exceeded', () {
      final p = _profile(warningPct: 100);
      expect(_evaluate(profile: p, daily: const MacroTotals(calories: 2000)), isEmpty);
      expect(
        _evaluate(profile: p, daily: const MacroTotals(calories: 2001)).single.severity,
        'exceeded',
      );
    });

    test('the lowest threshold, 70%, warns from 70%', () {
      final p = _profile(warningPct: 70);
      expect(_evaluate(profile: p, daily: const MacroTotals(calories: 1399)), isEmpty);
      expect(
        _evaluate(profile: p, daily: const MacroTotals(calories: 1400)).single.severity,
        'warning',
      );
    });

    test('each of the four nutrients is checked against its own goal', () {
      final alerts = _evaluate(
        daily: const MacroTotals(calories: 2500, proteinG: 130, carbsG: 260, fatG: 70),
      );
      expect(alerts.map((a) => a.nutrient).toSet(), {'calories', 'protein', 'carbs', 'fat'});
      expect(alerts.every((a) => a.severity == 'exceeded'), isTrue);
    });

    test('fibre, sugar and sodium never raise alerts', () {
      expect(
        _evaluate(daily: const MacroTotals(fiberG: 9999, sugarG: 9999, sodiumMg: 99999)),
        isEmpty,
      );
    });
  });

  group('toggles', () {
    test('a nutrient that is switched off raises nothing, daily or weekly', () {
      final p = _profile(calories: false);
      final alerts = _evaluate(
        profile: p,
        daily: const MacroTotals(calories: 9000),
        weekly: const MacroTotals(calories: 90000),
      );
      expect(alerts, isEmpty);
    });

    test('with every nutrient off nothing is raised however much is eaten', () {
      final p = _profile(calories: false, proteinOn: false, carbsOn: false, fatOn: false);
      const huge = MacroTotals(calories: 1e6, proteinG: 1e6, carbsG: 1e6, fatG: 1e6);
      expect(_evaluate(profile: p, daily: huge, weekly: huge), isEmpty);
    });

    test('weekly monitoring off leaves daily alerts working', () {
      final p = _profile(weekly: false);
      final alerts = _evaluate(
        profile: p,
        daily: const MacroTotals(calories: 2500),
        weekly: const MacroTotals(calories: 99999),
      );
      expect(alerts.single.scope, 'daily');
    });

    test('weekly alerts fire on the weekly goal, independently of the day', () {
      final alerts = _evaluate(
        daily: const MacroTotals(calories: 100),
        weekly: const MacroTotals(calories: 14001),
      );
      expect(alerts.single.scope, 'weekly');
      expect(alerts.single.severity, 'exceeded');
      expect(alerts.single.targetValue, 14000);
    });
  });

  group('messages and values', () {
    test('an exceeded message states the overshoot, total and goal', () {
      final a = _evaluate(daily: const MacroTotals(calories: 2350)).single;
      expect(a.message, contains('350'));
      expect(a.message, contains('2350'));
      expect(a.message, contains('2000'));
      expect(a.message, contains('kcal'));
      expect(a.currentValue, 2350);
      expect(a.targetValue, 2000);
    });

    test('a warning message states the percentage', () {
      final a = _evaluate(daily: const MacroTotals(proteinG: 95)).single;
      expect(a.message, contains('95%'));
      expect(a.message.toLowerCase(), contains('protein'));
    });

    test('weekly and daily messages say which they are', () {
      final alerts = _evaluate(
        daily: const MacroTotals(calories: 2100),
        weekly: const MacroTotals(calories: 15000),
      );
      final daily = alerts.firstWhere((a) => a.scope == 'daily');
      final weekly = alerts.firstWhere((a) => a.scope == 'weekly');
      expect(daily.message, startsWith('Daily'));
      expect(weekly.message, startsWith('Weekly'));
    });

    test('every message fits the 240 character limit, even for huge totals', () {
      const huge = MacroTotals(calories: 1e15, proteinG: 1e15, carbsG: 1e15, fatG: 1e15);
      for (final a in _evaluate(daily: huge, weekly: huge)) {
        expect(a.message.length, inInclusiveRange(1, 240));
        expect(a.toMap()['currentValue'], 100000);
      }
    });

    test('alerts carry the day they were raised for and a valid time', () {
      final a = _evaluate(daily: const MacroTotals(calories: 3000)).single;
      expect(a.dateKey, '2026-03-11');
      expect(DateTime.tryParse(a.createdAt), isNotNull);
      expect(a.dismissed, isFalse);
    });
  });

  group('ids and de-duplication', () {
    test('the id has the documented shape', () {
      final a = _evaluate(daily: const MacroTotals(calories: 3000)).single;
      expect(a.id, 'u1_alert_daily_calories_exceeded_2026-03-11');
    });

    test('a weekly id uses the Monday of that week', () {
      final a = _evaluate(weekly: const MacroTotals(calories: 99999)).single;
      expect(a.id, 'u1_alert_weekly_calories_exceeded_2026-03-09');
    });

    test('Monday and Sunday of one week share a weekly id; the next Monday does not', () {
      String idFor(String day) => _evaluate(
        dateKey: day,
        weekly: const MacroTotals(calories: 99999),
      ).single.id;
      expect(idFor('2026-03-09'), endsWith('2026-03-09')); // Monday
      expect(idFor('2026-03-15'), endsWith('2026-03-09')); // Sunday
      expect(idFor('2026-03-16'), endsWith('2026-03-16')); // next Monday
    });

    test('a week that spans a year end is keyed by its Monday in the old year', () {
      // Thursday 31 Dec 2026 and Friday 1 Jan 2027 share Monday 28 Dec 2026.
      String idFor(String day) => _evaluate(
        dateKey: day,
        weekly: const MacroTotals(calories: 99999),
      ).single.id;
      expect(idFor('2026-12-31'), endsWith('2026-12-28'));
      expect(idFor('2027-01-01'), endsWith('2026-12-28'));
      expect(idFor('2027-01-03'), endsWith('2026-12-28'));
      expect(idFor('2027-01-04'), endsWith('2027-01-04'));
    });

    test('a week that contains a leap day is keyed correctly', () {
      // Thursday 29 Feb 2024; its Monday is 26 Feb, its Sunday 3 Mar.
      String idFor(String day) => _evaluate(
        dateKey: day,
        weekly: const MacroTotals(calories: 99999),
      ).single.id;
      expect(idFor('2024-02-29'), endsWith('2024-02-26'));
      expect(idFor('2024-03-03'), endsWith('2024-02-26'));
    });

    test('an alert that already exists is not raised again', () {
      final first = _evaluate(daily: const MacroTotals(calories: 3000));
      final second = _evaluate(daily: const MacroTotals(calories: 3500), existing: first);
      expect(second, isEmpty);
    });

    test('a dismissed alert still counts as already raised', () {
      final first = _evaluate(daily: const MacroTotals(calories: 3000)).single;
      final dismissed = MacroAlert(
        id: first.id,
        ownerId: first.ownerId,
        dateKey: first.dateKey,
        scope: first.scope,
        nutrient: first.nutrient,
        severity: first.severity,
        message: first.message,
        currentValue: first.currentValue,
        targetValue: first.targetValue,
        dismissed: true,
        createdAt: first.createdAt,
      );
      expect(
        _evaluate(daily: const MacroTotals(calories: 3200), existing: [dismissed]),
        isEmpty,
      );
    });

    test('a warning is followed by exceeded once the goal is passed', () {
      final warned = _evaluate(daily: const MacroTotals(calories: 1900));
      expect(warned.single.severity, 'warning');
      final next = _evaluate(daily: const MacroTotals(calories: 2100), existing: warned);
      expect(next.single.severity, 'exceeded');
    });

    test('once exceeded, dropping back into the warning band raises no warning', () {
      final exceeded = _evaluate(daily: const MacroTotals(calories: 2100));
      final after = _evaluate(daily: const MacroTotals(calories: 1900), existing: exceeded);
      expect(after, isEmpty);
    });

    test('the same totals on the next day raise fresh daily alerts', () {
      final day1 = _evaluate(daily: const MacroTotals(calories: 3000));
      final day2 = _evaluate(
        dateKey: '2026-03-12',
        daily: const MacroTotals(calories: 3000),
        existing: day1,
      );
      expect(day2.single.id, endsWith('2026-03-12'));
    });

    test('two people never share an alert id', () {
      final a = _evaluate(owner: 'u1', daily: const MacroTotals(calories: 3000)).single;
      final b = _evaluate(owner: 'u2', daily: const MacroTotals(calories: 3000)).single;
      expect(a.id, isNot(b.id));
      expect(a.id.split('_').first, 'u1');
      expect(b.id.split('_').first, 'u2');
    });

    test('with nobody signed in the id is still well formed', () {
      final a = _evaluate(owner: '', daily: const MacroTotals(calories: 3000)).single;
      expect(a.id, 'local_alert_daily_calories_exceeded_2026-03-11');
    });

    test('a malformed day falls back to a valid date key in the id', () {
      final a = _evaluate(dateKey: 'not-a-date', daily: const MacroTotals(calories: 3000)).single;
      expect(RegExp(r'_\d{4}-\d{2}-\d{2}$').hasMatch(a.id), isTrue);
      expect(RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(a.dateKey), isTrue);
    });
  });

  group('odd goals and totals', () {
    test('a zero or negative goal raises nothing instead of dividing by zero', () {
      for (final goal in [0, -100]) {
        final p = UserProfile.defaults().copyWith(
          dailyCalorieGoal: goal,
          dailyProteinGoal: goal,
          dailyCarbsGoal: goal,
          dailyFatGoal: goal,
          weeklyCalorieGoal: goal,
          weeklyProteinGoal: goal,
          weeklyCarbsGoal: goal,
          weeklyFatGoal: goal,
          alertOnProteinExceeded: true,
        );
        const eaten = MacroTotals(calories: 500, proteinG: 50, carbsG: 50, fatG: 50);
        expect(_evaluate(profile: p, daily: eaten, weekly: eaten), isEmpty);
      }
    });

    test('negative totals raise nothing', () {
      expect(
        _evaluate(daily: const MacroTotals(calories: -5000, proteinG: -1)),
        isEmpty,
      );
    });

    test('a total that is not a number raises nothing and does not throw', () {
      expect(_evaluate(daily: const MacroTotals(calories: double.nan)), isEmpty);
    });

    // BUG: an infinite total (which the Log screen's custom food form can
    // produce, see log_screen_test.dart) makes the evaluator call
    // `.round()` on infinity and throw, instead of raising one exceeded
    // alert or nothing.
    test('an infinite total does not throw', () {
      expect(
        () => _evaluate(daily: const MacroTotals(calories: double.infinity)),
        returnsNormally,
      );
    });

    test('at most eight alerts can come from one evaluation', () {
      const huge = MacroTotals(calories: 1e6, proteinG: 1e6, carbsG: 1e6, fatG: 1e6);
      final alerts = _evaluate(daily: huge, weekly: huge);
      expect(alerts, hasLength(8));
      expect(alerts.map((a) => a.id).toSet(), hasLength(8));
    });
  });
}
