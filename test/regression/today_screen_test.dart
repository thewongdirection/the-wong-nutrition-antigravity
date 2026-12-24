// Today screen: rings, daily and weekly view, day navigation, meal sections,
// alerts, body strip, quick actions, and behaviour at the extremes.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/widgets/calorie_figures.dart';
import 'package:the_wong_nutrition/widgets/macro_charts.dart';
import 'package:the_wong_nutrition/widgets/macro_ring.dart';
import 'package:the_wong_nutrition/widgets/meal_entry_card.dart';

import 'support.dart';

/// A window tall enough to show the whole Today screen without scrolling.
const _tall = Size(412, 2400);

NutritionStore _store() {
  final store = localStore();
  addTearDown(store.dispose);
  return store;
}

void main() {
  group('empty day', () {
    testWidgets('shows the title, zero rings and four empty meal sections', (tester) async {
      final store = _store();
      await pumpApp(tester, store, size: _tall);

      expect(find.text('The Wong Nutrition'), findsOneWidget);
      expect(find.text('Daily Intake'), findsOneWidget);
      expect(find.text('of 2,200 kcal'), findsOneWidget);
      expect(find.text('2,200 left · today'), findsOneWidget);
      expect(find.text("Today's Meals"), findsOneWidget);
      // The day's total and each of the four empty meal groups.
      expect(find.text('0 kcal'), findsNWidgets(5));
      for (final label in ['Breakfast', 'Lunch', 'Dinner', 'Snacks']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Nothing logged yet. Tap to add.'), findsNWidgets(4));
      expect(find.byType(MealEntryCard), findsNothing);
      expect(find.byType(MacroRing), findsNWidgets(3));
      expect(find.text('of 165g'), findsOneWidget);
      expect(find.text('of 220g'), findsOneWidget);
      expect(find.text('of 70g'), findsOneWidget);
    });

    testWidgets('has no alert banner, no badge and no body strip', (tester) async {
      await pumpApp(tester, _store(), size: _tall);
      expect(find.byTooltip('Dismiss alert'), findsNothing);
      expect(find.text('Weight'), findsNothing);
      final badge = tester.widget<Badge>(find.byType(Badge).first);
      expect(badge.isLabelVisible, isFalse);
    });

    testWidgets('signed out, the status pill offers sign-in and tapping it is harmless', (
      tester,
    ) async {
      final store = _store();
      await pumpApp(tester, store, size: _tall);
      expect(find.text('Sign In'), findsOneWidget);
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();
      expect(store.isSignedIn, isFalse);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Sign-in popups can be blocked'), findsNothing);
    });
  });

  group('calorie ring and macro rings', () {
    testWidgets('show what was eaten and what is left', (tester) async {
      final store = _store();
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      await pumpApp(tester, store, size: _tall);

      final ring = find.byType(CalorieRing);
      expect(find.descendant(of: ring, matching: find.text('400')), findsOneWidget);
      expect(find.text('1,800 left · today'), findsOneWidget);
      expect(tester.widget<MacroRing>(find.widgetWithText(MacroRing, 'Protein')).consumed, 20);
      expect(tester.widget<MacroRing>(find.widgetWithText(MacroRing, 'Carbs')).consumed, 50);
      expect(tester.widget<MacroRing>(find.widgetWithText(MacroRing, 'Fat')).consumed, 10);
    });

    testWidgets('exactly at the goal reads zero left, not over', (tester) async {
      final store = _store();
      await store.logFood(
        food: sampleFood(calories: 2200, proteinG: 0, carbsG: 0, fatG: 0),
        mealType: MealType.lunch,
      );
      await pumpApp(tester, store, size: _tall);
      expect(find.text('0 left · today'), findsOneWidget);
      expect(find.textContaining('over · today'), findsNothing);
    });

    testWidgets('over the goal shows the overshoot and marks the macro as over', (tester) async {
      final store = _store();
      await store.logFood(
        food: sampleFood(calories: 2500, proteinG: 200, carbsG: 10, fatG: 10),
        mealType: MealType.dinner,
      );
      await pumpApp(tester, store, size: _tall);
      expect(find.text('+300 over · today'), findsOneWidget);
      expect(find.text('over 165g'), findsOneWidget);
      expect(find.text('of 220g'), findsOneWidget);
    });

    testWidgets('a ten-fold over-run still lays out and never shows more than a full ring', (
      tester,
    ) async {
      final store = _store();
      // Two entries: a single entry is bounded at 15,000 kcal.
      for (var i = 0; i < 2; i++) {
        await store.logFood(
          food: sampleFood(calories: 10000, proteinG: 1000, carbsG: 2000, fatG: 1000),
          mealType: MealType.dinner,
        );
      }
      await pumpApp(tester, store, size: _tall);
      expect(find.text('+17,800 over · today'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fractions round to whole numbers on screen', (tester) async {
      final store = _store();
      await store.logFood(
        food: sampleFood(calories: 99.5, proteinG: 0.4, carbsG: 0.5, fatG: 0),
        mealType: MealType.snack,
      );
      await pumpApp(tester, store, size: _tall);
      expect(
        find.descendant(of: find.byType(CalorieRing), matching: find.text('100')),
        findsOneWidget,
      );
      expect(find.text('100 kcal'), findsWidgets);
    });

    testWidgets('a goal of zero does not divide by zero', (tester) async {
      final store = _store();
      await store.saveProfile(
        store.profile.copyWith(
          dailyCalorieGoal: 0,
          dailyProteinGoal: 0,
          dailyCarbsGoal: 0,
          dailyFatGoal: 0,
          dailyWaterMlGoal: 0,
        ),
      );
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      await store.addWater(500);
      await pumpApp(tester, store, size: _tall);
      expect(tester.takeException(), isNull);
      expect(find.byType(CalorieRing), findsOneWidget);
    });
  });

  group('daily and weekly view', () {
    testWidgets('weekly shows the week total against the weekly goal', (tester) async {
      final store = _store();
      final today = store.selectedDate;
      // Another day in the same Monday-to-Sunday week.
      final other = today.weekday == DateTime.monday
          ? DateTime(today.year, today.month, today.day + 1)
          : DateTime(today.year, today.month, today.day - 1);
      store.selectDate(other);
      await store.logFood(food: sampleFood(calories: 300), mealType: MealType.lunch);
      store.selectDate(today);
      await store.logFood(food: sampleFood(calories: 500), mealType: MealType.lunch);

      await pumpApp(tester, store, size: _tall);
      final ring = find.byType(CalorieRing);
      expect(find.descendant(of: ring, matching: find.text('500')), findsOneWidget);

      await tester.tap(find.text('Weekly'));
      await tester.pumpAndSettle();
      expect(find.text('Weekly Budget'), findsOneWidget);
      expect(find.descendant(of: ring, matching: find.text('800')), findsOneWidget);
      expect(find.text('of 15,400 kcal'), findsOneWidget);
      expect(find.text('14,600 left · week'), findsOneWidget);
      expect(find.text('of 1155g'), findsOneWidget);

      await tester.tap(find.text('Daily'));
      await tester.pumpAndSettle();
      expect(find.text('Daily Intake'), findsOneWidget);
      expect(find.descendant(of: ring, matching: find.text('500')), findsOneWidget);
    });

    testWidgets('the meal list stays on the selected day while weekly is shown', (tester) async {
      final store = _store();
      await store.logFood(food: sampleFood(calories: 500), mealType: MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      await toggleMealGroup(tester, 'Lunch');
      await tester.tap(find.text('Weekly'));
      await tester.pumpAndSettle();
      expect(find.byType(MealEntryCard), findsOneWidget);
      expect(find.text("Today's Meals"), findsOneWidget);
    });
  });

  group('day navigation', () {
    testWidgets('previous and next move one day; the title says which day', (tester) async {
      final store = _store();
      final today = store.selectedDate;
      await store.logFood(food: sampleFood(name: 'Today Dish'), mealType: MealType.lunch);
      await pumpApp(tester, store, size: _tall);

      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      expect(store.selectedDate, DateTime(today.year, today.month, today.day - 1));
      expect(find.text("Today's Meals"), findsNothing);
      expect(find.textContaining('Meals · '), findsOneWidget);
      expect(find.text('Today Dish'), findsNothing);
      expect(find.text('Nothing logged yet. Tap to add.'), findsNWidgets(4));

      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
      expect(store.selectedDate, today);
      expect(find.text("Today's Meals"), findsOneWidget);
      expect(find.text('Today Dish'), findsOneWidget);
    });

    testWidgets('tapping the date returns to today from far away', (tester) async {
      final store = _store();
      final today = store.selectedDate;
      await pumpApp(tester, store, size: _tall);
      store.selectDate(DateTime(2024, 2, 29));
      await tester.pumpAndSettle();
      expect(find.text('Thu, Feb 29'), findsOneWidget);
      await tester.tap(find.text('Thu, Feb 29'));
      await tester.pumpAndSettle();
      expect(store.selectedDate, today);
    });

    testWidgets('stepping across a year end shows the right dates', (tester) async {
      final store = _store();
      await pumpApp(tester, store, size: _tall);
      store.selectDate(DateTime(2026, 12, 31));
      await tester.pumpAndSettle();
      expect(find.text('Thu, Dec 31'), findsOneWidget);
      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
      expect(find.text('Fri, Jan 1'), findsOneWidget);
      expect(store.selectedDateKey, '2027-01-01');
    });

    testWidgets('a meal added while viewing another day lands on that day', (tester) async {
      final store = _store();
      await pumpApp(tester, store, size: _tall);
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      final viewed = store.selectedDateKey;
      await store.logFood(food: sampleFood(name: 'Late Entry'), mealType: MealType.dinner);
      await tester.pumpAndSettle();
      expect(find.text('Late Entry'), findsOneWidget);
      expect(store.allMeals.single.dateKey, viewed);
    });

    testWidgets('twenty rapid taps on previous day move exactly twenty days', (tester) async {
      final store = _store();
      final today = store.selectedDate;
      await pumpApp(tester, store, size: _tall);
      for (var i = 0; i < 20; i++) {
        await tester.tap(find.byTooltip('Previous day'));
      }
      await tester.pumpAndSettle();
      expect(store.selectedDate, DateTime(today.year, today.month, today.day - 20));
      expect(tester.takeException(), isNull);
    });
  });

  group('meal sections', () {
    testWidgets('each food sits under its meal with that meal\'s total', (tester) async {
      final store = _store();
      await store.logFood(
        food: sampleFood(name: 'Toast', calories: 150),
        mealType: MealType.breakfast,
      );
      await store.logFood(
        food: sampleFood(name: 'Egg', calories: 70),
        mealType: MealType.breakfast,
      );
      await store.logFood(
        food: sampleFood(name: 'Apple', calories: 95),
        mealType: MealType.snack,
      );
      await pumpApp(tester, store, size: _tall);
      await toggleMealGroup(tester, 'Breakfast');
      await toggleMealGroup(tester, 'Snacks');

      expect(find.byType(MealEntryCard), findsNWidgets(3));
      expect(find.text('220 kcal'), findsOneWidget); // breakfast total
      expect(find.text('315 kcal'), findsOneWidget); // day total
      expect(find.text('Nothing logged yet. Tap to add.'), findsNWidgets(2));

      // Order on screen: Breakfast, its two foods, then Snacks and its food.
      final toastY = tester.getTopLeft(find.text('Toast')).dy;
      final lunchY = tester.getTopLeft(find.text('Lunch')).dy;
      final appleY = tester.getTopLeft(find.text('Apple')).dy;
      final snacksY = tester.getTopLeft(find.text('Snacks')).dy;
      expect(toastY, lessThan(lunchY));
      expect(appleY, greaterThan(snacksY));
    });

    testWidgets('removing the last meal brings back the empty state and zero totals', (
      tester,
    ) async {
      final store = _store();
      await store.logFood(food: sampleFood(name: 'Only Dish'), mealType: MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      expect(find.text('Only Dish'), findsOneWidget);

      await toggleMealGroup(tester, 'Lunch');
      await tester.tap(find.byTooltip('Remove meal'));
      await tester.pumpAndSettle();
      expect(find.text('Only Dish'), findsNothing);
      expect(find.byType(MealEntryCard), findsNothing);
      expect(find.text('Nothing logged yet. Tap to add.'), findsNWidgets(4));
      expect(find.text('2,200 left · today'), findsOneWidget);
      expect(store.allMeals, isEmpty);
    });

    testWidgets('removing one of two identical foods removes just one', (tester) async {
      final store = _store();
      await store.logFood(food: sampleFood(name: 'Twin'), mealType: MealType.lunch);
      await store.logFood(food: sampleFood(name: 'Twin'), mealType: MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      await toggleMealGroup(tester, 'Lunch');
      expect(find.text('Twin'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Remove meal').first);
      await tester.pumpAndSettle();
      expect(find.text('Twin'), findsOneWidget);
      expect(store.allMeals, hasLength(1));
    });

    testWidgets('a double tap on remove deletes one meal, not two', (tester) async {
      final store = _store();
      await store.logFood(food: sampleFood(name: 'First'), mealType: MealType.lunch);
      await store.logFood(food: sampleFood(name: 'Second'), mealType: MealType.lunch);
      await pumpApp(tester, store, size: _tall);
      await toggleMealGroup(tester, 'Lunch');
      final target = find.descendant(
        of: find.widgetWithText(MealEntryCard, 'First'),
        matching: find.byTooltip('Remove meal'),
      );
      final where = tester.getCenter(target);
      await tester.tapAt(where);
      await tester.tapAt(where);
      await tester.pumpAndSettle();
      expect(store.allMeals.map((m) => m.foodName), isNot(contains('First')));
      // The second tap lands where the next card moved to only after a frame;
      // within one frame it must not take a second meal with it.
      expect(store.allMeals, hasLength(1));
    });

    testWidgets('the add button of a meal opens Log with that meal chosen', (tester) async {
      final store = _store();
      await pumpApp(tester, store, size: _tall);
      await tester.tap(find.byTooltip('Add to Snacks'));
      await tester.pumpAndSettle();
      expect(find.text('Log Meal'), findsOneWidget);
      final chip = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Snacks'));
      expect(chip.selected, isTrue);
    });

    testWidgets('tapping an empty meal row opens Log for that meal', (tester) async {
      final store = _store();
      await pumpApp(tester, store, size: _tall);
      await tester.tap(find.text('Nothing logged yet. Tap to add.').first);
      await tester.pumpAndSettle();
      expect(find.text('Log Meal'), findsOneWidget);
      expect(
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Breakfast')).selected,
        isTrue,
      );
    });

    testWidgets('very long, emoji and right-to-left names lay out on a narrow phone', (
      tester,
    ) async {
      final store = _store();
      final names = [
        'Extraordinarily long dish name that goes on and on ' * 3,
        '🍜🍣🍛🍲🥗🍱🍙🍚🍘🍥🥮🍡🥟🦪🍤',
        'كبسة دجاج مع الأرز والمكسرات والزبيب',
        'Supercalifragilisticexpialidocious' * 4,
      ];
      for (final n in names) {
        await store.logFood(food: sampleFood(name: n), mealType: MealType.lunch);
      }
      await pumpApp(tester, store, size: const Size(320, 2400));
      // Closed (the one-line preview) and open (the cards) must both lay out.
      expect(tester.takeException(), isNull);
      await toggleMealGroup(tester, 'Lunch');
      expect(find.byType(MealEntryCard), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    });
  });

  group('alerts', () {
    Future<NutritionStore> overEverything() async {
      final store = _store();
      await store.saveProfile(
        store.profile.copyWith(
          dailyCalorieGoal: 800,
          dailyProteinGoal: 20,
          dailyCarbsGoal: 20,
          dailyFatGoal: 10,
          alertOnProteinExceeded: true,
          alertOnWeeklyExceeded: false,
        ),
      );
      await store.logFood(
        food: sampleFood(calories: 900, proteinG: 30, carbsG: 30, fatG: 20),
        mealType: MealType.lunch,
      );
      return store;
    }

    testWidgets('at most two banners show, and the badge counts every active alert', (
      tester,
    ) async {
      final store = await overEverything();
      expect(store.activeAlerts, hasLength(4));
      await pumpApp(tester, store, size: _tall);
      expect(find.byTooltip('Dismiss alert'), findsNWidgets(2));
      final badge = tester.widget<Badge>(find.byType(Badge).first);
      expect(badge.isLabelVisible, isTrue);
      expect(find.descendant(of: find.byType(Badge), matching: find.text('4')), findsWidgets);
    });

    testWidgets('dismissing a banner brings the next one up until none are left', (tester) async {
      final store = await overEverything();
      await pumpApp(tester, store, size: _tall);
      for (var remaining = 4; remaining > 0; remaining--) {
        expect(store.activeAlerts, hasLength(remaining));
        await tester.tap(find.byTooltip('Dismiss alert').first);
        await tester.pumpAndSettle();
      }
      expect(store.activeAlerts, isEmpty);
      expect(find.byTooltip('Dismiss alert'), findsNothing);
      expect(tester.widget<Badge>(find.byType(Badge).first).isLabelVisible, isFalse);
    });

    testWidgets('a warning and an exceeded alert read differently', (tester) async {
      final store = _store();
      await store.saveProfile(store.profile.copyWith(dailyCalorieGoal: 1000));
      await store.logFood(
        food: sampleFood(calories: 950, proteinG: 0, carbsG: 0, fatG: 0),
        mealType: MealType.lunch,
      );
      await pumpApp(tester, store, size: _tall);
      expect(find.textContaining('Approaching daily Calories limit'), findsOneWidget);
      await store.logFood(
        food: sampleFood(calories: 100, proteinG: 0, carbsG: 0, fatG: 0),
        mealType: MealType.lunch,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Daily Calories target exceeded by 50 kcal'), findsOneWidget);
    });
  });

  group('body strip', () {
    testWidgets('appears once a body metric exists, with a dash for unknown body fat', (
      tester,
    ) async {
      final store = _store();
      await store.saveBodyMetric(
        BodyMetric(
          id: '',
          ownerId: '',
          dateKey: store.selectedDateKey,
          weightKg: 71.44,
          activeCaloriesKcal: 456.6,
          steps: 12345,
          source: 'manual',
          recordedAt: DateTime.now().toUtc().toIso8601String(),
        ),
        adaptGoalsIfEnabled: false,
      );
      await pumpApp(tester, store, size: _tall);
      expect(find.text('71.4 kg'), findsOneWidget);
      // One dash is the unknown body fat; the other is the burned figure,
      // which has no Health Connect to read from in this test.
      expect(find.text('—'), findsNWidgets(2));
      expect(
        find.descendant(of: find.byType(CalorieFigures), matching: find.text('—')),
        findsOneWidget,
      );
      expect(find.text('457 kcal'), findsOneWidget);
      expect(find.text('12,345'), findsOneWidget);
    });
  });

  group('quick actions', () {
    testWidgets('the SG FoodID tile opens the Log tab', (tester) async {
      await pumpApp(tester, _store(), size: _tall);
      await tester.tap(find.text('SG FoodID'));
      await tester.pumpAndSettle();
      expect(find.text('Log Meal'), findsOneWidget);
    });

    testWidgets('the Meal Photo tile opens the photo sheet', (tester) async {
      await pumpApp(tester, _store(), size: _tall);
      await tester.tap(find.text('Meal Photo'));
      await tester.pumpAndSettle();
      expect(find.text('Snap & Analyze Meal Photo'), findsOneWidget);
      expect(find.text('Take Photo'), findsOneWidget);
      expect(find.text('Gallery'), findsOneWidget);
    });

    testWidgets('the Barcode tile opens the barcode sheet', (tester) async {
      await pumpApp(tester, _store(), size: _tall);
      await tester.tap(find.text('Barcode'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Scan Barcode'), findsOneWidget);
      expect(find.text('Lookup'), findsOneWidget);
    });
  });

  group('platform', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    testWidgets('on Android, pulling down is offered for Health Connect sync', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await pumpApp(tester, _store());
      expect(find.byType(RefreshIndicator), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('on iPhone there is no Health Connect pull-to-sync', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await pumpApp(tester, _store());
      expect(find.byType(RefreshIndicator), findsNothing);
      expect(find.text('The Wong Nutrition'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('many meals', () {
    testWidgets('a day with 500 foods builds, scrolls and totals correctly', (tester) async {
      final store = _store();
      await tester.runAsync(() async {
        for (var i = 0; i < 500; i++) {
          await store.logFood(
            food: sampleFood(name: 'Food $i', calories: 4, proteinG: 0, carbsG: 0, fatG: 0),
            mealType: MealType.values[i % 4],
          );
        }
      });
      final watch = Stopwatch()..start();
      await pumpApp(tester, store, size: const Size(412, 915));
      watch.stop();
      expect(tester.takeException(), isNull);
      expect(find.text('2,000 kcal'), findsOneWidget);
      expect(find.text('200 left · today'), findsOneWidget);
      expect(watch.elapsed.inSeconds, lessThan(30), reason: 'first build of 500 foods');

      final scroll = Stopwatch()..start();
      await tester.fling(find.byType(ListView).first, const Offset(0, -3000), 5000);
      await tester.pumpAndSettle();
      scroll.stop();
      expect(tester.takeException(), isNull);
      expect(scroll.elapsed.inSeconds, lessThan(30));
    });
  });
}
