// Insights screen: averages, protein consistency, range switch, weekly
// budget rows, the calorie chart, weight trend and the body metric form.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/widgets/macro_charts.dart';

import 'support.dart';

const _tall = Size(412, 2600);

NutritionStore _store() {
  final store = localStore();
  addTearDown(store.dispose);
  return store;
}

/// Logs one food [daysAgo] days before the day the store opened on.
Future<void> _logDaysAgo(
  NutritionStore store,
  int daysAgo, {
  double calories = 0,
  double protein = 0,
}) async {
  final today = store.selectedDate;
  store.selectDate(DateTime(today.year, today.month, today.day - daysAgo));
  await store.logFood(
    food: sampleFood(calories: calories, proteinG: protein, carbsG: 0, fatG: 0),
    mealType: MealType.lunch,
  );
  store.selectDate(today);
}

Future<void> _openInsights(WidgetTester tester, NutritionStore store, {Size size = _tall}) async {
  await pumpApp(tester, store, size: size);
  await openTab(tester, 'Insights');
}

void main() {
  group('no data', () {
    testWidgets('shows zeros, the goal, and prompts instead of charts', (tester) async {
      await _openInsights(tester, _store());
      expect(find.text('Insights'), findsWidgets);
      expect(find.text('Daily Calories'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('Goal: 2,200'), findsOneWidget);
      expect(find.text('0 kcal'), findsOneWidget);
      expect(find.text('0 / 7 days'), findsOneWidget);
      expect(find.text('0% consistency'), findsOneWidget);
      expect(find.text('— kg'), findsOneWidget);
      expect(find.textContaining('log weight to see trend'), findsOneWidget);
      expect(find.text('0 / 15400 kcal'), findsOneWidget);
      expect(find.text('OVER'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('signed out, it says sign-in is needed for cloud sync', (tester) async {
      await _openInsights(tester, _store());
      expect(
        find.text('Sign in with Google to enable live cross-device cloud sync'),
        findsOneWidget,
      );
      expect(find.textContaining('Synced to Google account'), findsNothing);
    });
  });

  group('daily average', () {
    testWidgets('averages only the days that have something logged', (tester) async {
      final store = _store();
      await _logDaysAgo(store, 0, calories: 2000);
      await _logDaysAgo(store, 3, calories: 2400);
      await _openInsights(tester, store);
      expect(find.text('2,200'), findsOneWidget);
      expect(find.text('2,200 kcal'), findsOneWidget);
      expect(find.text('+0% vs goal'), findsOneWidget);
    });

    testWidgets('shows how far the average is above or below the goal', (tester) async {
      final above = _store();
      await _logDaysAgo(above, 0, calories: 2420);
      await _openInsights(tester, above);
      expect(find.text('+10% vs goal'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      final below = _store();
      await _logDaysAgo(below, 0, calories: 1980);
      await _openInsights(tester, below);
      expect(find.text('-10% vs goal'), findsOneWidget);
    });

    testWidgets('several foods on one day count as one day', (tester) async {
      final store = _store();
      await _logDaysAgo(store, 1, calories: 500);
      await _logDaysAgo(store, 1, calories: 700);
      await _openInsights(tester, store);
      expect(find.text('1,200 kcal'), findsOneWidget);
    });

    testWidgets('days outside the range are left out, and 30D brings them in', (tester) async {
      final store = _store();
      await _logDaysAgo(store, 0, calories: 1000);
      await _logDaysAgo(store, 7, calories: 3000); // just outside the 7 days
      await _logDaysAgo(store, 29, calories: 2000); // the first of the 30 days
      await _logDaysAgo(store, 30, calories: 9000); // just outside the 30 days
      await _openInsights(tester, store);
      expect(find.text('1,000 kcal'), findsOneWidget);

      await tester.tap(find.text('30D'));
      await tester.pumpAndSettle();
      expect(find.text('2,000 kcal'), findsOneWidget);

      await tester.tap(find.text('7D'));
      await tester.pumpAndSettle();
      expect(find.text('1,000 kcal'), findsOneWidget);
    });

    testWidgets('a zero calorie goal does not divide by zero', (tester) async {
      final store = _store();
      await store.saveProfile(
        store.profile.copyWith(dailyCalorieGoal: 0, weeklyCalorieGoal: 0, dailyProteinGoal: 0),
      );
      await _logDaysAgo(store, 0, calories: 500, protein: 20);
      await _openInsights(tester, store);
      expect(tester.takeException(), isNull);
      expect(find.text('500 kcal'), findsOneWidget);
    });
  });

  group('protein consistency', () {
    testWidgets('a day counts from 90% of the protein goal', (tester) async {
      final store = _store(); // goal 165 g, so the line is 148.5 g
      await _logDaysAgo(store, 0, calories: 100, protein: 149);
      await _logDaysAgo(store, 1, calories: 100, protein: 148);
      await _logDaysAgo(store, 2, calories: 100, protein: 300);
      await _openInsights(tester, store);
      expect(find.text('2 / 7 days'), findsOneWidget);
      expect(find.text('29% consistency'), findsOneWidget);

      await tester.tap(find.text('30D'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 30 days'), findsOneWidget);
      expect(find.text('7% consistency'), findsOneWidget);
    });

    testWidgets('every day hit reads 100%', (tester) async {
      final store = _store();
      for (var d = 0; d < 7; d++) {
        await _logDaysAgo(store, d, calories: 100, protein: 200);
      }
      await _openInsights(tester, store);
      expect(find.text('7 / 7 days'), findsOneWidget);
      expect(find.text('100% consistency'), findsOneWidget);
    });
  });

  group('calorie chart', () {
    testWidgets('has one bar per day: 7, then 30', (tester) async {
      final store = _store();
      await _logDaysAgo(store, 0, calories: 1800);
      await _openInsights(tester, store);
      expect(tester.widget<CalorieBarChart>(find.byType(CalorieBarChart)).points, hasLength(7));
      await tester.tap(find.text('30D'));
      await tester.pumpAndSettle();
      expect(tester.widget<CalorieBarChart>(find.byType(CalorieBarChart)).points, hasLength(30));
      expect(tester.takeException(), isNull);
    });

    testWidgets('each bar can be read by its date and calories', (tester) async {
      final store = _store();
      await _logDaysAgo(store, 0, calories: 1800);
      await _openInsights(tester, store);
      expect(find.byTooltip('${store.selectedDateKey}: 1800 kcal'), findsOneWidget);
    });

    testWidgets('a day ten times over the goal still fits the chart', (tester) async {
      final store = _store();
      await _logDaysAgo(store, 0, calories: 22000);
      await _logDaysAgo(store, 1, calories: 1);
      await _openInsights(tester, store);
      expect(tester.takeException(), isNull);
      final box = tester.getSize(find.byType(CalorieBarChart));
      expect(box.height, 150);
    });
  });

  group('weekly budget rows', () {
    testWidgets('show the week against the weekly goals and flag what is over', (tester) async {
      final store = _store();
      await store.saveProfile(
        store.profile.copyWith(weeklyCalorieGoal: 5600, weeklyProteinGoal: 1155),
      );
      await _logDaysAgo(store, 0, calories: 6000, protein: 100);
      await _openInsights(tester, store);
      expect(find.text('6000 / 5600 kcal'), findsOneWidget);
      expect(find.text('100 / 1155g'), findsOneWidget);
      expect(find.text('OVER'), findsOneWidget);
    });

    testWidgets('exactly at the weekly goal is not flagged', (tester) async {
      final store = _store();
      await store.saveProfile(store.profile.copyWith(weeklyCalorieGoal: 5600));
      await _logDaysAgo(store, 0, calories: 5600);
      await _openInsights(tester, store);
      expect(find.text('5600 / 5600 kcal'), findsOneWidget);
      expect(find.text('OVER'), findsNothing);
    });
  });

  group('weight and body composition', () {
    BodyMetric metric(String date, double weight, {double bf = 18, double bmi = 0, double bmr = 0}) =>
        BodyMetric(
          id: '',
          ownerId: '',
          dateKey: date,
          weightKg: weight,
          bodyFatPct: bf,
          leanBodyMassKg: weight * (1 - bf / 100),
          bmi: bmi,
          bmrKcal: bmr,
          source: 'manual',
          recordedAt: '${date}T08:00:00.000Z',
        );

    testWidgets('shows the latest weight, the target and the composition figures', (
      tester,
    ) async {
      final store = _store();
      await store.saveBodyMetric(metric('2026-03-09', 72.0), adaptGoalsIfEnabled: false);
      await store.saveBodyMetric(
        metric('2026-03-10', 71.26, bf: 17.5, bmi: 23.4, bmr: 1650),
        adaptGoalsIfEnabled: false,
      );
      await _openInsights(tester, store);
      expect(find.text('71.3 kg'), findsOneWidget);
      expect(find.text('Target: 70.0 kg · Body Recomp'), findsOneWidget);
      expect(find.text('17.5%'), findsOneWidget);
      expect(find.text('23.4'), findsOneWidget);
      expect(find.text('1650'), findsOneWidget);
      // Oldest on the left, newest on the right.
      expect(find.text('03-09'), findsOneWidget);
      expect(find.text('03-10'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('03-09')).dx,
        lessThan(tester.getTopLeft(find.text('03-10')).dx),
      );
    });

    testWidgets('unknown BMI and BMR show a dash; one reading draws without error', (
      tester,
    ) async {
      final store = _store();
      await store.saveBodyMetric(metric('2026-03-10', 70), adaptGoalsIfEnabled: false);
      await _openInsights(tester, store);
      expect(find.text('—'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('ninety identical readings draw a flat line without error', (tester) async {
      final store = _store();
      for (var d = 1; d <= 28; d++) {
        await store.saveBodyMetric(
          metric('2026-02-${d.toString().padLeft(2, '0')}', 70),
          adaptGoalsIfEnabled: false,
        );
      }
      await _openInsights(tester, store);
      expect(tester.takeException(), isNull);
      expect(find.byType(WeightSparklineChart), findsOneWidget);
    });
  });

  group('body metric form', () {
    Future<void> openForm(WidgetTester tester) async {
      await tester.tap(find.text('+ Log'));
      await tester.pumpAndSettle();
      expect(find.text('Log Body Composition & Activity'), findsOneWidget);
    }

    Finder field(String label) => find.widgetWithText(TextField, label);

    testWidgets('opens with example values when nothing has been logged', (tester) async {
      await _openInsights(tester, _store());
      await openForm(tester);
      expect(find.widgetWithText(TextField, '71.4'), findsOneWidget);
      expect(find.widgetWithText(TextField, '16.5'), findsOneWidget);
      expect(find.widgetWithText(TextField, '174'), findsOneWidget);
      expect(find.widgetWithText(TextField, '460'), findsOneWidget);
      expect(find.widgetWithText(TextField, '9200'), findsOneWidget);
    });

    testWidgets('saves a manual metric with derived lean mass, BMI and BMR', (tester) async {
      final store = _store();
      await _openInsights(tester, store);
      await openForm(tester);
      await tester.enterText(field('Weight (kg)'), '80');
      await tester.enterText(field('Body Fat (%)'), '25');
      await tester.enterText(field('Height (cm)'), '200');
      await tester.enterText(field('Active kcal'), '500');
      await tester.enterText(field('Daily Steps'), '12000');
      await tester.tap(find.text('Save & Adapt Targets'));
      await tester.pumpAndSettle();

      final m = store.latestBodyMetric!;
      expect(m.source, 'manual');
      expect(m.dateKey, store.selectedDateKey);
      expect(m.weightKg, 80);
      expect(m.bodyFatPct, 25);
      expect(m.leanBodyMassKg, closeTo(60, 1e-9));
      expect(m.bmi, closeTo(20, 1e-9));
      expect(m.bmrKcal, closeTo(370 + 21.6 * 60, 1e-9));
      expect(m.activeCaloriesKcal, 500);
      expect(m.steps, 12000);
      expect(find.text('Body composition saved & goals updated.'), findsOneWidget);
      expect(find.text('80.0 kg'), findsOneWidget);
      expect(find.text('Log Body Composition & Activity'), findsNothing);
    });

    testWidgets('saving adapts the goals when auto-adapt is on', (tester) async {
      final store = _store();
      await _openInsights(tester, store);
      await openForm(tester);
      await tester.enterText(field('Weight (kg)'), '80');
      await tester.enterText(field('Body Fat (%)'), '25');
      await tester.enterText(field('Active kcal'), '500');
      await tester.tap(find.text('Save & Adapt Targets'));
      await tester.pumpAndSettle();
      // lean 60 kg -> BMR 1666 -> TDEE 1666*1.15+500 = 2415.9 -> recomp -150
      expect(store.profile.dailyCalorieGoal, 2266);
      expect(store.profile.weeklyCalorieGoal, 2266 * 7);
      expect(find.text('Goal: 2,266'), findsOneWidget);
    });

    testWidgets('saving leaves the goals alone when auto-adapt is off', (tester) async {
      final store = _store();
      await store.saveProfile(store.profile.copyWith(healthConnectAutoAdapt: false));
      await _openInsights(tester, store);
      await openForm(tester);
      await tester.enterText(field('Weight (kg)'), '120');
      await tester.tap(find.text('Save & Adapt Targets'));
      await tester.pumpAndSettle();
      expect(store.profile.dailyCalorieGoal, 2200);
    });

    testWidgets('blank and non-numeric fields fall back instead of failing', (tester) async {
      final store = _store();
      await store.saveProfile(store.profile.copyWith(healthConnectAutoAdapt: false));
      await _openInsights(tester, store);
      await openForm(tester);
      await tester.enterText(field('Weight (kg)'), 'heavy');
      await tester.enterText(field('Body Fat (%)'), '');
      await tester.enterText(field('Height (cm)'), 'tall');
      await tester.enterText(field('Active kcal'), '');
      await tester.enterText(field('Daily Steps'), '9,200');
      await tester.tap(find.text('Save & Adapt Targets'));
      await tester.pumpAndSettle();
      final m = store.latestBodyMetric!;
      expect(m.weightKg, 70);
      expect(m.bodyFatPct, 0);
      expect(m.leanBodyMassKg, 0);
      expect(m.steps, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the form reopens with the last saved values', (tester) async {
      final store = _store();
      await store.saveProfile(store.profile.copyWith(healthConnectAutoAdapt: false));
      await _openInsights(tester, store);
      await openForm(tester);
      await tester.enterText(field('Weight (kg)'), '66.6');
      await tester.tap(find.text('Save & Adapt Targets'));
      await tester.pumpAndSettle();
      await openForm(tester);
      expect(find.widgetWithText(TextField, '66.6'), findsOneWidget);
    });

    // BUG: the body metric form keeps numbers outside the documented bounds
    // (weight 25..300 kg, body fat 0..75 %) when cloud sync is off, so an
    // impossible weight is shown on Insights and Today exactly as typed.
    testWidgets('an impossible weight is not shown as typed', (tester) async {
      final store = _store();
      await store.saveProfile(store.profile.copyWith(healthConnectAutoAdapt: false));
      await _openInsights(tester, store);
      await openForm(tester);
      await tester.enterText(field('Weight (kg)'), '-80');
      await tester.tap(find.text('Save & Adapt Targets'));
      await tester.pumpAndSettle();
      expect(find.text('-80.0 kg'), findsNothing);
      expect(store.latestBodyMetric!.weightKg, inInclusiveRange(25, 300));
    });
  });

  group('Health Connect button', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    testWidgets('on iPhone it explains that Health Connect is Android only', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final store = _store();
      await _openInsights(tester, store);
      await tester.tap(find.text('Sync Google Health Connect'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('runs natively on Android'), findsOneWidget);
      expect(store.bodyMetrics, isEmpty);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('on Android without Health Connect it reports the failure and recovers', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final store = _store();
      await _openInsights(tester, store);
      await tester.tap(find.text('Sync Google Health Connect'));
      await tester.pump();
      // The answer from the missing service arrives outside the test clock.
      for (var i = 0; i < 20 && find.text('Sync Google Health Connect').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sync Google Health Connect'), findsOneWidget, reason: 'button is back');
      expect(find.textContaining('Health Connect'), findsWidgets);
      expect(store.bodyMetrics, isEmpty);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
