// Day, week, month and year boundaries, leap day, and local-versus-UTC day
// keys. The whole suite is also meant to be run under different time zones:
//   TZ=Asia/Singapore flutter test test/regression      (UTC+8)
//   TZ=Pacific/Honolulu flutter test test/regression    (UTC-10)
// Every assertion here is written to hold in any zone.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import 'support.dart';

Future<void> _logOn(NutritionStore store, DateTime day, {double calories = 100}) async {
  store.selectDate(day);
  await store.logFood(
    food: sampleFood(calories: calories, proteinG: 10, carbsG: 0, fatG: 0),
    mealType: MealType.lunch,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late NutritionStore store;

  setUp(() {
    store = localStore();
    addTearDown(store.dispose);
  });

  group('the selected day', () {
    test('ignores the time of day', () {
      store.selectDate(DateTime(2026, 3, 10, 23, 59, 59, 999));
      expect(store.selectedDateKey, '2026-03-10');
      expect(store.selectedDate, DateTime(2026, 3, 10));
      store.selectDate(DateTime(2026, 3, 11, 0, 0, 0, 0));
      expect(store.selectedDateKey, '2026-03-11');
    });

    test('one millisecond either side of midnight are different days', () async {
      await _logOn(store, DateTime(2026, 3, 10, 23, 59, 59, 999), calories: 100);
      await _logOn(store, DateTime(2026, 3, 11, 0, 0, 0, 0), calories: 200);
      store.selectDate(DateTime(2026, 3, 10));
      expect(store.selectedDayTotals.calories, 100);
      store.selectDate(DateTime(2026, 3, 11));
      expect(store.selectedDayTotals.calories, 200);
    });

    test('stepping a day forward and back crosses month and year ends', () {
      DateTime step(int days) => DateTime(
        store.selectedDate.year,
        store.selectedDate.month,
        store.selectedDate.day + days,
      );
      store.selectDate(DateTime(2026, 12, 31));
      store.selectDate(step(1));
      expect(store.selectedDateKey, '2027-01-01');
      store.selectDate(step(-1));
      expect(store.selectedDateKey, '2026-12-31');

      store.selectDate(DateTime(2026, 1, 31));
      store.selectDate(step(1));
      expect(store.selectedDateKey, '2026-02-01');

      store.selectDate(DateTime(2026, 3, 1));
      store.selectDate(step(-1));
      expect(store.selectedDateKey, '2026-02-28');
    });

    test('leap day exists in 2024 and 2028 and not in 2026', () {
      store.selectDate(DateTime(2024, 2, 28));
      store.selectDate(DateTime(2024, 2, 29));
      expect(store.selectedDateKey, '2024-02-29');
      store.selectDate(DateTime(2028, 2, 29));
      expect(store.selectedDateKey, '2028-02-29');
      // DateTime normalises 29 Feb in a common year to 1 March.
      store.selectDate(DateTime(2026, 2, 29));
      expect(store.selectedDateKey, '2026-03-01');
    });

    test('a meal logged on leap day is found on leap day only', () async {
      await _logOn(store, DateTime(2024, 2, 29), calories: 321);
      expect(store.selectedDayMeals.single.dateKey, '2024-02-29');
      store.selectDate(DateTime(2024, 2, 28));
      expect(store.selectedDayMeals, isEmpty);
      store.selectDate(DateTime(2024, 3, 1));
      expect(store.selectedDayMeals, isEmpty);
    });

    test('a day reached through a UTC DateTime uses that DateTime\'s own date', () {
      store.selectDate(DateTime.utc(2026, 6, 15, 23, 30));
      expect(store.selectedDateKey, '2026-06-15');
    });
  });

  group('local day versus UTC day', () {
    test('the day key is the phone\'s local calendar day, not the UTC day', () async {
      final now = DateTime.now();
      final fresh = localStore();
      addTearDown(fresh.dispose);
      await fresh.logFood(food: sampleFood(), mealType: MealType.lunch);
      final entry = fresh.allMeals.single;
      final after = DateTime.now();

      expect(
        entry.dateKey,
        anyOf(InputSanitizer.formatDateKey(now), InputSanitizer.formatDateKey(after)),
      );

      // loggedAt is UTC. When the zone offset pushes local time onto another
      // calendar day than UTC, the two must differ, and the day key must
      // follow the local one.
      final loggedUtc = DateTime.parse(entry.loggedAt);
      expect(loggedUtc.isUtc, isTrue);
      final utcKey = InputSanitizer.formatDateKey(loggedUtc);
      final localKey = InputSanitizer.formatDateKey(loggedUtc.toLocal());
      expect(entry.dateKey, localKey);
      if (utcKey != localKey) {
        expect(entry.dateKey, isNot(utcKey));
      }
    });

    test('a UTC instant maps to the right local day in UTC+8 and UTC-10', () {
      // Pure arithmetic, so it holds whatever zone the tests run in.
      final instant = DateTime.utc(2026, 12, 31, 18, 30); // 18:30 UTC on 31 Dec
      final singapore = instant.add(const Duration(hours: 8));
      final honolulu = instant.subtract(const Duration(hours: 10));
      expect(InputSanitizer.formatDateKey(singapore), '2027-01-01');
      expect(InputSanitizer.formatDateKey(honolulu), '2026-12-31');
      expect(InputSanitizer.formatDateKey(instant), '2026-12-31');
    });

    test('the zone the suite runs in is reported so a run can be checked', () {
      final offset = DateTime.now().timeZoneOffset;
      // Any real zone lies between UTC-12 and UTC+14.
      expect(offset.inHours, inInclusiveRange(-12, 14));
      printOnFailure('Suite ran at UTC offset $offset');
    });
  });

  group('week totals (Monday to Sunday)', () {
    test('Monday and Sunday count; the Sunday before and Monday after do not', () async {
      await _logOn(store, DateTime(2026, 3, 8), calories: 1); // Sunday before
      await _logOn(store, DateTime(2026, 3, 9), calories: 10); // Monday
      await _logOn(store, DateTime(2026, 3, 12), calories: 100); // Thursday
      await _logOn(store, DateTime(2026, 3, 15), calories: 1000); // Sunday
      await _logOn(store, DateTime(2026, 3, 16), calories: 10000); // Monday after

      for (final day in [9, 10, 11, 12, 13, 14, 15]) {
        store.selectDate(DateTime(2026, 3, day));
        expect(store.currentWeekTotals.calories, 1110, reason: 'viewing 2026-03-$day');
      }
      store.selectDate(DateTime(2026, 3, 8));
      expect(store.currentWeekTotals.calories, 1);
      store.selectDate(DateTime(2026, 3, 16));
      expect(store.currentWeekTotals.calories, 10000);
    });

    test('a week across a year end adds both years together', () async {
      await _logOn(store, DateTime(2026, 12, 28), calories: 1); // Monday
      await _logOn(store, DateTime(2026, 12, 31), calories: 10); // Thursday
      await _logOn(store, DateTime(2027, 1, 1), calories: 100); // Friday
      await _logOn(store, DateTime(2027, 1, 3), calories: 1000); // Sunday
      await _logOn(store, DateTime(2027, 1, 4), calories: 10000); // next Monday

      store.selectDate(DateTime(2026, 12, 31));
      expect(store.currentWeekTotals.calories, 1111);
      store.selectDate(DateTime(2027, 1, 2));
      expect(store.currentWeekTotals.calories, 1111);
      store.selectDate(DateTime(2027, 1, 4));
      expect(store.currentWeekTotals.calories, 10000);
    });

    test('a week across a month end and a leap day adds every day', () async {
      await _logOn(store, DateTime(2024, 2, 26), calories: 1); // Monday
      await _logOn(store, DateTime(2024, 2, 29), calories: 10); // leap day
      await _logOn(store, DateTime(2024, 3, 3), calories: 100); // Sunday
      store.selectDate(DateTime(2024, 3, 1));
      expect(store.currentWeekTotals.calories, 111);
    });

    test('week totals include protein, carbs and fat', () async {
      store.selectDate(DateTime(2026, 3, 10));
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      store.selectDate(DateTime(2026, 3, 14));
      await store.logFood(food: sampleFood(), mealType: MealType.lunch);
      final t = store.currentWeekTotals;
      expect(t.proteinG, 40);
      expect(t.carbsG, 100);
      expect(t.fatG, 20);
    });
  });

  group('calorieSeries', () {
    test('seven days end on the selected day, oldest first, with weekday letters', () {
      store.selectDate(DateTime(2026, 3, 15)); // Sunday
      final s = store.calorieSeries(7);
      expect(s.map((p) => p.dateKey), [
        '2026-03-09',
        '2026-03-10',
        '2026-03-11',
        '2026-03-12',
        '2026-03-13',
        '2026-03-14',
        '2026-03-15',
      ]);
      expect(s.map((p) => p.label).join(), 'MTWTFSS');
      expect(s.every((p) => p.calories == 0 && p.proteinG == 0), isTrue);
    });

    test('thirty days use the day of the month as the label', () {
      store.selectDate(DateTime(2026, 3, 15));
      final s = store.calorieSeries(30);
      expect(s, hasLength(30));
      expect(s.first.dateKey, '2026-02-14');
      expect(s.first.label, '14');
      expect(s.last.dateKey, '2026-03-15');
      expect(s.last.label, '15');
      expect(s.map((p) => p.dateKey).toSet(), hasLength(30));
    });

    test('thirty days ending on 1 March of a leap year include 29 February', () {
      store.selectDate(DateTime(2024, 3, 1));
      final keys = store.calorieSeries(30).map((p) => p.dateKey).toList();
      expect(keys, contains('2024-02-29'));
      expect(keys.first, '2024-02-01');
    });

    test('thirty days ending on 1 March of a common year skip 29 February', () {
      store.selectDate(DateTime(2026, 3, 1));
      final keys = store.calorieSeries(30).map((p) => p.dateKey).toList();
      expect(keys, isNot(contains('2026-02-29')));
      expect(keys.first, '2026-01-31');
    });

    test('a series across a year end is continuous', () {
      store.selectDate(DateTime(2027, 1, 3));
      final keys = store.calorieSeries(7).map((p) => p.dateKey).toList();
      expect(keys.first, '2026-12-28');
      expect(keys, contains('2026-12-31'));
      expect(keys, contains('2027-01-01'));
    });

    test('each point carries that day\'s calories and protein', () async {
      await _logOn(store, DateTime(2026, 3, 13), calories: 300);
      await _logOn(store, DateTime(2026, 3, 15), calories: 500);
      await _logOn(store, DateTime(2026, 3, 15), calories: 250);
      final s = store.calorieSeries(7);
      final byKey = {for (final p in s) p.dateKey: p};
      expect(byKey['2026-03-13']!.calories, 300);
      expect(byKey['2026-03-13']!.proteinG, 10);
      expect(byKey['2026-03-14']!.calories, 0);
      expect(byKey['2026-03-15']!.calories, 750);
      expect(byKey['2026-03-15']!.proteinG, 20);
    });

    test('one day and zero days are handled', () {
      store.selectDate(DateTime(2026, 3, 15));
      expect(store.calorieSeries(1).single.dateKey, '2026-03-15');
      expect(store.calorieSeries(0), isEmpty);
    });

    test('days around the clock changes of zones that have them are not skipped or doubled', () {
      // Building days from calendar fields must give 30 distinct, consecutive
      // keys even where a local day is 23 or 25 hours long.
      for (final end in [DateTime(2026, 3, 30), DateTime(2026, 11, 2), DateTime(2026, 4, 6)]) {
        store.selectDate(end);
        final keys = store.calorieSeries(30).map((p) => p.dateKey).toList();
        expect(keys.toSet(), hasLength(30), reason: 'ending $end');
        for (var i = 1; i < keys.length; i++) {
          final a = DateTime.parse('${keys[i - 1]}T12:00:00Z');
          final b = DateTime.parse('${keys[i]}T12:00:00Z');
          expect(b.difference(a).inHours, 24, reason: '${keys[i - 1]} -> ${keys[i]}');
        }
      }
    });
  });

  group('hydration by day', () {
    test('water is kept per day and does not leak across midnight', () async {
      store.selectDate(DateTime(2026, 12, 31));
      await store.addWater(500);
      store.selectDate(DateTime(2027, 1, 1));
      expect(store.selectedDayWaterMl, 0);
      await store.addWater(250);
      store.selectDate(DateTime(2026, 12, 31));
      expect(store.selectedDayWaterMl, 500);
    });
  });
}
