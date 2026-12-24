// NutritionStore with cloud sync off: logging, deleting, totals, saved foods,
// body metrics, alerts and signed-out behaviour.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late NutritionStore store;

  setUp(() {
    store = localStore();
    addTearDown(store.dispose);
  });

  group('a fresh store', () {
    test('is signed out, empty and on today', () {
      expect(store.isSignedIn, isFalse);
      expect(store.user, isNull);
      expect(store.syncStatus, SyncStatus.signedOut);
      expect(store.allMeals, isEmpty);
      expect(store.selectedDayMeals, isEmpty);
      expect(store.savedFoods, isEmpty);
      expect(store.bodyMetrics, isEmpty);
      expect(store.latestBodyMetric, isNull);
      expect(store.alerts, isEmpty);
      expect(store.activeAlerts, isEmpty);
      expect(store.selectedDayWaterMl, 0);
      expect(store.selectedDayTotals.calories, 0);
      expect(store.currentWeekTotals.calories, 0);
      expect(store.selectedDateKey, InputSanitizer.formatDateKey(DateTime.now()));
      expect(store.popupFallbackNeeded, isFalse);
    });

    test('starts with the documented default goals', () {
      expect(store.profile.dailyCalorieGoal, 2200);
      expect(store.profile.fitnessGoalMode, FitnessGoalMode.recomp);
      expect(store.profile.healthConnectAutoAdapt, isTrue);
    });

    test('initialize is safe to call twice and never needs the network', () async {
      await store.initialize();
      await store.initialize();
      expect(store.isSignedIn, isFalse);
      expect(store.syncStatus, SyncStatus.signedOut);
    });

    test('sign-in does nothing and reports failure when cloud sync is off', () async {
      expect(await store.signInWithGoogle(), isFalse);
      expect(store.isSignedIn, isFalse);
    });

    test('sign-out is safe when nobody is signed in', () async {
      await store.signOut();
      expect(store.isSignedIn, isFalse);
    });
  });

  group('logFood', () {
    test('adds one entry for the selected day and meal with scaled macros', () async {
      await store.logFood(food: sampleFood(), mealType: MealType.dinner, servings: 1.5);
      final e = store.selectedDayMeals.single;
      expect(e.mealType, MealType.dinner);
      expect(e.foodName, 'Sample Bowl');
      expect(e.servings, 1.5);
      expect(e.calories, 600);
      expect(e.proteinG, 30);
      expect(e.carbsG, 75);
      expect(e.fatG, 15);
      expect(e.dateKey, store.selectedDateKey);
    });

    test('scales fibre, sugar and sodium too', () async {
      await store.logFood(
        food: sampleFood(fiberG: 4, sugarG: 6, sodiumMg: 500),
        mealType: MealType.lunch,
        servings: 2,
      );
      final e = store.selectedDayMeals.single;
      expect(e.fiberG, 8);
      expect(e.sugarG, 12);
      expect(e.sodiumMg, 1000);
    });

    test('servings are clamped to 0.05 .. 50, and bad values mean one serving', () async {
      Future<double> log(double servings) async {
        final s = localStore();
        addTearDown(s.dispose);
        await s.logFood(food: sampleFood(), mealType: MealType.lunch, servings: servings);
        return s.selectedDayMeals.single.servings;
      }

      expect(await log(0), 0.05);
      expect(await log(-3), 0.05);
      expect(await log(0.05), 0.05);
      expect(await log(50), 50);
      expect(await log(50.5), 50);
      expect(await log(1e9), 50);
      expect(await log(double.nan), 1);
      expect(await log(double.infinity), 1);
    });

    test('the entry id is prefixed for the local owner and is unique', () async {
      for (var i = 0; i < 5; i++) {
        await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      }
      final ids = store.allMeals.map((m) => m.id).toList();
      expect(ids.every((id) => id.startsWith('local_meal_')), isTrue);
      expect(ids.toSet(), hasLength(5));
    });

    test('the newest entry comes first', () async {
      await store.logFood(food: sampleFood(name: 'First'), mealType: MealType.lunch);
      await store.logFood(food: sampleFood(name: 'Second'), mealType: MealType.lunch);
      expect(store.allMeals.first.foodName, 'Second');
    });

    test('source: photo wins, then barcode, then the food\'s own source', () async {
      const photo = 'data:image/png;base64,iVBORw0KGgo=';
      await store.logFood(
        food: sampleFood(barcode: '8888021200018', source: FoodSource.openFoodFacts),
        mealType: MealType.lunch,
        photoDataUrl: photo,
      );
      expect(store.allMeals.first.source, FoodSource.photo);

      await store.logFood(
        food: sampleFood(barcode: '8888021200018', source: FoodSource.openFoodFacts),
        mealType: MealType.lunch,
      );
      expect(store.allMeals.first.source, FoodSource.barcode);
      expect(store.allMeals.first.barcode, '8888021200018');

      await store.logFood(
        food: sampleFood(source: FoodSource.sgFoodId),
        mealType: MealType.lunch,
      );
      expect(store.allMeals.first.source, FoodSource.sgFoodId);
    });

    test('a malformed barcode on the food is dropped, not stored', () async {
      await store.logFood(
        food: sampleFood(barcode: '../../etc', source: FoodSource.openFoodFacts),
        mealType: MealType.lunch,
      );
      expect(store.allMeals.single.barcode, '');
      expect(store.allMeals.single.source, FoodSource.openFoodFacts);
    });

    test('loggedAt is a UTC ISO-8601 time close to now', () async {
      final before = DateTime.now().toUtc();
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      final logged = DateTime.parse(store.allMeals.single.loggedAt);
      expect(logged.isUtc, isTrue);
      expect(logged.difference(before).inSeconds.abs(), lessThan(5));
    });

    test('a zero-calorie food can be logged and counts as zero', () async {
      await store.logFood(
        food: sampleFood(calories: 0, proteinG: 0, carbsG: 0, fatG: 0),
        mealType: MealType.snack,
      );
      expect(store.selectedDayMeals, hasLength(1));
      expect(store.selectedDayTotals.calories, 0);
    });

    test('long, emoji and right-to-left names are kept as typed', () async {
      const names = ['🍜 Laksa lemak 🌶️', 'كبسة دجاج', '海南鸡饭（白斩）'];
      for (final n in names) {
        await store.logFood(food: sampleFood(name: n), mealType: MealType.lunch);
        expect(store.allMeals.first.foodName, n);
      }
    });

    test('listeners hear about a logged meal', () async {
      var calls = 0;
      store.addListener(() => calls++);
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      expect(calls, greaterThan(0));
    });

    // BUG: with cloud sync off, logFood keeps the raw multiplied numbers in
    // memory. The documented bound for a meal entry is calories 0..15000
    // (ARCHITECTURE section 3); the cloud path applies it through toMap, the
    // local path and the alert check made straight after logging do not.
    test('a logged entry respects the documented 15,000 kcal bound', () async {
      await store.logFood(
        food: sampleFood(calories: 10000, proteinG: 1000, carbsG: 2000, fatG: 1000),
        mealType: MealType.dinner,
        servings: 50,
      );
      final e = store.selectedDayMeals.single;
      expect(e.calories, lessThanOrEqualTo(15000));
      expect(e.proteinG, lessThanOrEqualTo(1000));
      expect(e.carbsG, lessThanOrEqualTo(2000));
      expect(e.fatG, lessThanOrEqualTo(1000));
    });

    // BUG: a food with negative macros (the Log screen's custom food form
    // accepts "-500") is stored as typed and lowers the day's total.
    test('a food with negative calories never lowers the day total', () async {
      await store.logFood(food: sampleFood(calories: 300), mealType: MealType.lunch);
      await store.logFood(
        food: sampleFood(calories: -500, proteinG: -10, carbsG: -10, fatG: -10),
        mealType: MealType.lunch,
      );
      expect(store.selectedDayTotals.calories, greaterThanOrEqualTo(300));
      expect(store.selectedDayTotals.proteinG, greaterThanOrEqualTo(0));
    });
  });

  group('deleteMeal', () {
    test('removes only that entry', () async {
      await store.logFood(food: sampleFood(name: 'A'), mealType: MealType.lunch);
      await store.logFood(food: sampleFood(name: 'B'), mealType: MealType.lunch);
      final a = store.allMeals.firstWhere((m) => m.foodName == 'A');
      await store.deleteMeal(a);
      expect(store.allMeals.map((m) => m.foodName), ['B']);
    });

    test('deleting the last meal leaves an empty day with zero totals', () async {
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      await store.deleteMeal(store.allMeals.single);
      expect(store.allMeals, isEmpty);
      expect(store.selectedDayMeals, isEmpty);
      expect(store.selectedDayTotals.calories, 0);
      expect(store.currentWeekTotals.calories, 0);
    });

    test('deleting the same entry twice is harmless', () async {
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      final e = store.allMeals.single;
      await store.deleteMeal(e);
      await store.deleteMeal(e);
      expect(store.allMeals, isEmpty);
    });

    test('deleting an entry that was never logged changes nothing', () async {
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      await store.deleteMeal(sampleEntry(id: 'never-logged'));
      expect(store.allMeals, hasLength(1));
    });

    test('alerts already raised stay after the meal that caused them is removed', () async {
      await store.saveProfile(store.profile.copyWith(dailyCalorieGoal: 800));
      await store.logFood(food: sampleFood(calories: 900), mealType: MealType.lunch);
      expect(store.activeAlerts, isNotEmpty);
      await store.deleteMeal(store.allMeals.single);
      // The record of the alert is kept; it can be dismissed by the person.
      expect(store.alerts, isNotEmpty);
    });
  });

  group('alerts raised by logging', () {
    setUp(() async {
      await store.saveProfile(
        store.profile.copyWith(
          dailyCalorieGoal: 1000,
          weeklyCalorieGoal: 7000,
          warningThresholdPct: 90,
        ),
      );
    });

    test('nothing below the warning threshold', () async {
      final raised = await store.logFood(
        food: sampleFood(calories: 500, carbsG: 1, fatG: 1),
        mealType: MealType.lunch,
      );
      expect(raised, isEmpty);
      expect(store.activeAlerts, isEmpty);
    });

    test('a warning, then exceeded, each raised once', () async {
      final food = sampleFood(calories: 450, carbsG: 1, fatG: 1);
      await store.logFood(food: food, mealType: MealType.lunch);
      final second = await store.logFood(food: food, mealType: MealType.lunch); // 900
      expect(second.map((a) => a.severity), ['warning']);
      final third = await store.logFood(food: food, mealType: MealType.lunch); // 1350
      expect(third.map((a) => a.severity), ['exceeded']);
      final fourth = await store.logFood(food: food, mealType: MealType.lunch);
      expect(fourth, isEmpty);
      expect(store.alerts, hasLength(2));
    });

    test('dismissing hides an alert from the active list and keeps the record', () async {
      await store.logFood(
        food: sampleFood(calories: 1500, carbsG: 1, fatG: 1),
        mealType: MealType.lunch,
      );
      final alert = store.activeAlerts.single;
      await store.dismissAlert(alert);
      expect(store.activeAlerts, isEmpty);
      expect(store.alerts.single.dismissed, isTrue);
      // Dismissing again is harmless.
      await store.dismissAlert(alert);
      expect(store.alerts, hasLength(1));
    });

    test('a dismissed alert is not raised again the same day', () async {
      final food = sampleFood(calories: 1500, carbsG: 1, fatG: 1);
      await store.logFood(food: food, mealType: MealType.lunch);
      await store.dismissAlert(store.activeAlerts.single);
      final again = await store.logFood(food: food, mealType: MealType.dinner);
      expect(again, isEmpty);
      expect(store.activeAlerts, isEmpty);
    });

    test('going over the goal on another day raises that day\'s own alert', () async {
      final food = sampleFood(calories: 1500, carbsG: 1, fatG: 1);
      store.selectDate(DateTime(2026, 3, 10));
      await store.logFood(food: food, mealType: MealType.lunch);
      store.selectDate(DateTime(2026, 3, 11));
      final next = await store.logFood(food: food, mealType: MealType.lunch);
      expect(next.where((a) => a.scope == 'daily').single.dateKey, '2026-03-11');
    });
  });

  group('many meals in one day', () {
    test('500 entries: all kept, unique, summed, and fast enough', () async {
      final watch = Stopwatch()..start();
      for (var i = 0; i < 500; i++) {
        await store.logFood(
          food: sampleFood(name: 'Item $i', calories: 10, proteinG: 1, carbsG: 1, fatG: 0),
          mealType: MealType.values[i % 4],
        );
      }
      watch.stop();
      expect(store.selectedDayMeals, hasLength(500));
      expect(store.allMeals.map((m) => m.id).toSet(), hasLength(500));
      expect(store.selectedDayTotals.calories, 5000);
      expect(store.selectedDayTotals.proteinG, 500);
      expect(store.currentWeekTotals.calories, 5000);
      expect(watch.elapsed.inSeconds, lessThan(20));

      final read = Stopwatch()..start();
      for (var i = 0; i < 100; i++) {
        store.selectedDayTotals;
        store.currentWeekTotals;
        store.calorieSeries(30);
      }
      read.stop();
      expect(read.elapsed.inSeconds, lessThan(5));
    });

    test('deleting from the middle of 500 keeps the other 499', () async {
      for (var i = 0; i < 500; i++) {
        await store.logFood(
          food: sampleFood(name: 'Item $i', calories: 10),
          mealType: MealType.lunch,
        );
      }
      final victim = store.allMeals[250];
      await store.deleteMeal(victim);
      expect(store.allMeals, hasLength(499));
      expect(store.allMeals.any((m) => m.id == victim.id), isFalse);
      expect(store.selectedDayTotals.calories, 4990);
    });
  });

  group('saved foods', () {
    test('saving puts the newest first and returns true', () async {
      expect(await store.saveCustomFood(sampleFood(id: 'a', name: 'A')), isTrue);
      expect(await store.saveCustomFood(sampleFood(id: 'b', name: 'B')), isTrue);
      expect(store.savedFoods.map((f) => f.name), ['B', 'A']);
    });

    test('saving the same id again replaces instead of duplicating', () async {
      await store.saveCustomFood(sampleFood(id: 'a', name: 'Old'));
      await store.saveCustomFood(sampleFood(id: 'a', name: 'New'));
      expect(store.savedFoods.map((f) => f.name), ['New']);
    });

    test('saved foods appear in local search', () async {
      await store.saveCustomFood(sampleFood(id: 'a', name: 'Grandma Soup'));
      final hits = store.foodDb.searchLocal(query: 'grandma', savedFoods: store.savedFoods);
      expect(hits.map((f) => f.name), ['Grandma Soup']);
    });
  });

  group('body metrics', () {
    BodyMetric metric({String id = '', double weight = 72, String date = '2026-03-10'}) =>
        BodyMetric(
          id: id,
          ownerId: '',
          dateKey: date,
          weightKg: weight,
          bodyFatPct: 18,
          source: 'manual',
          recordedAt: '${date}T08:00:00.000Z',
        );

    test('the newest saved metric is the latest', () async {
      await store.saveBodyMetric(metric(weight: 72));
      await store.saveBodyMetric(metric(weight: 71.5, date: '2026-03-11'));
      expect(store.bodyMetrics, hasLength(2));
      expect(store.latestBodyMetric!.weightKg, 71.5);
    });

    test('a metric without an owner prefix gets a local id', () async {
      await store.saveBodyMetric(metric());
      expect(store.latestBodyMetric!.id, startsWith('local_bm_'));
    });

    test('saving the same id again replaces it (same-day upsert)', () async {
      await store.saveBodyMetric(metric(id: 'local_hc_2026-03-10', weight: 72));
      await store.saveBodyMetric(metric(id: 'local_hc_2026-03-10', weight: 71));
      expect(store.bodyMetrics, hasLength(1));
      expect(store.latestBodyMetric!.weightKg, 71);
    });

    test('with auto-adapt on, saving a metric changes the goals', () async {
      final before = store.profile.dailyCalorieGoal;
      await store.saveBodyMetric(metric(weight: 110));
      expect(store.profile.dailyCalorieGoal, isNot(before));
      expect(store.profile.weeklyCalorieGoal, store.profile.dailyCalorieGoal * 7);
    });

    test('with auto-adapt off, goals stay as they were', () async {
      await store.saveProfile(store.profile.copyWith(healthConnectAutoAdapt: false));
      final before = store.profile.toMap()..remove('updatedAt');
      await store.saveBodyMetric(metric(weight: 110));
      final after = store.profile.toMap()..remove('updatedAt');
      expect(after, before);
    });

    test('adaptGoalsIfEnabled: false leaves goals alone even with auto-adapt on', () async {
      final before = store.profile.dailyCalorieGoal;
      await store.saveBodyMetric(metric(weight: 110), adaptGoalsIfEnabled: false);
      expect(store.profile.dailyCalorieGoal, before);
    });

    test('Health Connect sync off Android fails politely and stores nothing', () async {
      final outcome = await store.syncHealthConnect();
      expect(outcome.success, isFalse);
      expect(outcome.message, isNotEmpty);
      expect(store.bodyMetrics, isEmpty);
    });
  });

  group('profile', () {
    test('saveProfile replaces the profile and stamps a new updatedAt', () async {
      final old = store.profile.updatedAt;
      await Future<void>.delayed(const Duration(milliseconds: 2));
      expect(await store.saveProfile(store.profile.copyWith(dailyCalorieGoal: 1800)), isTrue);
      expect(store.profile.dailyCalorieGoal, 1800);
      expect(store.profile.updatedAt, isNot(old));
    });

    test('totals do not change when goals change', () async {
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      await store.saveProfile(store.profile.copyWith(dailyCalorieGoal: 5000));
      expect(store.selectedDayTotals.calories, 400);
    });
  });

  group('Gemini key and sign-out', () {
    test('initialize loads a saved key; sign-out wipes memory and storage', () async {
      final secrets = MemorySecretStore(fakeKey);
      final s = localStore(secrets: secrets);
      addTearDown(s.dispose);
      expect(s.photoAnalyzer.hasUserGeminiKey, isFalse);
      await s.initialize();
      expect(s.photoAnalyzer.hasUserGeminiKey, isTrue);
      await s.signOut();
      expect(s.photoAnalyzer.hasUserGeminiKey, isFalse);
      expect(await secrets.readGeminiKey(), '');
    });

    test('the key never appears in anything the store would sync', () async {
      final s = localStore(secrets: MemorySecretStore(fakeKey));
      addTearDown(s.dispose);
      await s.initialize();
      await s.logFood(food: sampleFood(), mealType: MealType.lunch);
      await s.saveCustomFood(sampleFood());
      final synced = [
        s.profile.toMap().toString(),
        for (final m in s.allMeals) m.toMap().toString(),
        for (final f in s.savedFoods) f.toCustomFoodMap('u1').toString(),
      ].join('\n');
      expect(synced, isNot(contains(fakeKey)));
    });
  });

  group('after dispose', () {
    test('late writes do not notify or throw', () async {
      final s = localStore();
      var calls = 0;
      s.addListener(() => calls++);
      s.dispose();
      await s.logFood(food: sampleFood(), mealType: MealType.lunch);
      await s.addWater(250);
      s.selectDate(DateTime(2026, 3, 10));
      expect(calls, 0);
    });
  });
}
