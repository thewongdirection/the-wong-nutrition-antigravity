// Models: what is written to and read from the cloud always sits inside the
// bounds listed in docs/ARCHITECTURE.md section 3 ("Key Field Constraints").
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';

import 'support.dart';

/// Values that a broken client, a hostile document or a model could supply.
const _hostileNumbers = <num>[
  -1e308,
  -1,
  -0.0,
  0,
  0.049,
  1e9,
  1e308,
  double.nan,
  double.infinity,
  double.negativeInfinity,
];

void _expectInRange(Object? value, num min, num max, String field) {
  expect(value, isA<num>(), reason: field);
  final n = value! as num;
  expect(n.isFinite, isTrue, reason: '$field must be finite');
  expect(n, inInclusiveRange(min, max), reason: field);
}

void main() {
  group('UserProfile', () {
    const intBounds = <String, (int, int)>{
      'dailyCalorieGoal': (800, 10000),
      'dailyProteinGoal': (20, 600),
      'dailyCarbsGoal': (0, 1200),
      'dailyFatGoal': (10, 400),
      'dailyWaterMlGoal': (500, 10000),
      'dailyStepsGoal': (1000, 100000),
      'weeklyCalorieGoal': (5600, 70000),
      'weeklyProteinGoal': (140, 4200),
      'weeklyCarbsGoal': (0, 8400),
      'weeklyFatGoal': (70, 2800),
      'warningThresholdPct': (70, 100),
      'reminderHour': (0, 23),
    };

    test('defaults already sit inside every documented bound', () {
      final map = UserProfile.defaults().toMap();
      intBounds.forEach((field, b) {
        _expectInRange(map[field], b.$1, b.$2, field);
        expect(map[field], isA<int>(), reason: '$field must be an integer');
      });
      _expectInRange(map['targetWeightKg'], 25, 300, 'targetWeightKg');
      expect(map['fitnessGoalMode'], isIn(['cut', 'maintain', 'lean_bulk', 'recomp']));
    });

    test('default weekly goals are seven times the daily goals', () {
      final p = UserProfile.defaults();
      expect(p.weeklyCalorieGoal, p.dailyCalorieGoal * 7);
      expect(p.weeklyProteinGoal, p.dailyProteinGoal * 7);
      expect(p.weeklyCarbsGoal, p.dailyCarbsGoal * 7);
      expect(p.weeklyFatGoal, p.dailyFatGoal * 7);
    });

    test('toMap clamps every integer goal at both ends', () {
      for (final extreme in [-999999, 0, 999999999]) {
        final map = UserProfile.defaults()
            .copyWith(
              dailyCalorieGoal: extreme,
              dailyProteinGoal: extreme,
              dailyCarbsGoal: extreme,
              dailyFatGoal: extreme,
              dailyWaterMlGoal: extreme,
              dailyStepsGoal: extreme,
              weeklyCalorieGoal: extreme,
              weeklyProteinGoal: extreme,
              weeklyCarbsGoal: extreme,
              weeklyFatGoal: extreme,
              warningThresholdPct: extreme,
              reminderHour: extreme,
              targetWeightKg: extreme.toDouble(),
            )
            .toMap();
        intBounds.forEach((field, b) {
          _expectInRange(map[field], b.$1, b.$2, '$field for $extreme');
          expect(map[field], isA<int>());
        });
        _expectInRange(map['targetWeightKg'], 25, 300, 'targetWeightKg');
      }
    });

    test('fromMap clamps hostile numbers in every numeric field', () {
      for (final n in _hostileNumbers) {
        final p = UserProfile.fromMap({
          for (final f in intBounds.keys) f: n,
          'targetWeightKg': n,
        });
        final map = p.toMap();
        intBounds.forEach((field, b) {
          _expectInRange(map[field], b.$1, b.$2, '$field for $n');
        });
        _expectInRange(p.targetWeightKg, 25, 300, 'targetWeightKg for $n');
      }
    });

    test('fromMap of an empty document gives usable defaults', () {
      final p = UserProfile.fromMap({});
      expect(p.dailyCalorieGoal, 2200);
      expect(p.dailyProteinGoal, 165);
      expect(p.dailyCarbsGoal, 220);
      expect(p.dailyFatGoal, 70);
      expect(p.dailyWaterMlGoal, 2500);
      expect(p.warningThresholdPct, 90);
      expect(p.reminderHour, 20);
      expect(p.fitnessGoalMode, FitnessGoalMode.maintain);
      expect(p.alertOnCaloriesExceeded, isTrue);
      expect(p.alertOnProteinExceeded, isFalse);
      expect(p.updatedAt, isNotEmpty);
    });

    test('round trip keeps every field', () {
      final original = UserProfile.defaults(ownerId: 'u1', displayName: 'Sample User')
          .copyWith(
            fitnessGoalMode: FitnessGoalMode.leanBulk,
            targetWeightKg: 68.5,
            dailyCalorieGoal: 2450,
            dailyProteinGoal: 150,
            dailyCarbsGoal: 300,
            dailyFatGoal: 80,
            dailyWaterMlGoal: 3000,
            dailyStepsGoal: 12000,
            weeklyCalorieGoal: 18000,
            weeklyProteinGoal: 1000,
            weeklyCarbsGoal: 2000,
            weeklyFatGoal: 600,
            alertOnCaloriesExceeded: false,
            alertOnProteinExceeded: true,
            alertOnCarbsExceeded: false,
            alertOnFatExceeded: false,
            alertOnWeeklyExceeded: false,
            warningThresholdPct: 75,
            reminderEnabled: false,
            reminderHour: 7,
            healthConnectAutoAdapt: false,
            updatedAt: '2026-03-10T12:00:00.000Z',
          );
      final back = UserProfile.fromMap(original.toMap());
      expect(back.toMap(), original.toMap());
    });

    test('the map has exactly the fields the Firestore rules allow', () {
      expect(UserProfile.defaults().toMap().keys.toSet(), {
        'ownerId',
        'displayName',
        'email',
        'fitnessGoalMode',
        'targetWeightKg',
        'dailyCalorieGoal',
        'dailyProteinGoal',
        'dailyCarbsGoal',
        'dailyFatGoal',
        'dailyWaterMlGoal',
        'dailyStepsGoal',
        'weeklyCalorieGoal',
        'weeklyProteinGoal',
        'weeklyCarbsGoal',
        'weeklyFatGoal',
        'alertOnCaloriesExceeded',
        'alertOnProteinExceeded',
        'alertOnCarbsExceeded',
        'alertOnFatExceeded',
        'alertOnWeeklyExceeded',
        'warningThresholdPct',
        'reminderEnabled',
        'reminderHour',
        'healthConnectAutoAdapt',
        'updatedAt',
      });
    });

    test('text fields are cut to their limits', () {
      final map = UserProfile.defaults(
        ownerId: 'o' * 500,
        displayName: 'n' * 500,
        email: 'e' * 500,
      ).toMap();
      expect((map['ownerId'] as String).length, 128);
      expect((map['displayName'] as String).length, 120);
      expect((map['email'] as String).length, 200);
    });

    test('copyWith with no arguments keeps values and refreshes updatedAt', () {
      final a = UserProfile.defaults().copyWith(updatedAt: '2020-01-01T00:00:00.000Z');
      final b = a.copyWith();
      expect(b.dailyCalorieGoal, a.dailyCalorieGoal);
      expect(b.fitnessGoalMode, a.fitnessGoalMode);
      expect(b.updatedAt, isNot('2020-01-01T00:00:00.000Z'));
    });
  });

  group('MealEntry', () {
    const bounds = <String, (double, double)>{
      'servings': (0.05, 50),
      'calories': (0, 15000),
      'proteinG': (0, 1000),
      'carbsG': (0, 2000),
      'fatG': (0, 1000),
      'fiberG': (0, 300),
      'sugarG': (0, 500),
      'sodiumMg': (0, 30000),
    };

    MealEntry withAll(double n) => MealEntry(
      id: 'x',
      ownerId: 'u1',
      dateKey: '2026-03-10',
      mealType: MealType.dinner,
      foodName: 'Sample',
      source: FoodSource.custom,
      servingLabel: '1',
      servings: n,
      calories: n,
      proteinG: n,
      carbsG: n,
      fatG: n,
      fiberG: n,
      sugarG: n,
      sodiumMg: n,
      loggedAt: '2026-03-10T12:00:00.000Z',
    );

    test('toMap clamps hostile numbers in every numeric field', () {
      for (final n in _hostileNumbers) {
        final map = withAll(n.toDouble()).toMap();
        bounds.forEach((field, b) {
          _expectInRange(map[field], b.$1, b.$2, '$field for $n');
        });
      }
    });

    test('fromMap clamps hostile numbers in every numeric field', () {
      for (final n in _hostileNumbers) {
        final e = MealEntry.fromMap('x', {for (final f in bounds.keys) f: n});
        final map = e.toMap();
        bounds.forEach((field, b) {
          _expectInRange(map[field], b.$1, b.$2, '$field for $n');
        });
      }
    });

    test('servings: exact limits are kept', () {
      expect(withAll(0.05).toMap()['servings'], 0.05);
      expect(withAll(50).toMap()['servings'], 50);
      expect(withAll(50.01).toMap()['servings'], 50);
      expect(withAll(0.0499).toMap()['servings'], 0.05);
    });

    test('a non-finite serving count falls back to one serving', () {
      expect(withAll(double.nan).toMap()['servings'], 1);
      expect(withAll(double.infinity).toMap()['servings'], 1);
    });

    test('fromMap of an empty document gives a safe, complete entry', () {
      final e = MealEntry.fromMap('id1', {});
      expect(e.id, 'id1');
      expect(e.foodName, 'Meal');
      expect(e.servingLabel, '1 serving');
      expect(e.mealType, MealType.lunch);
      expect(e.source, FoodSource.custom);
      expect(e.servings, 1);
      expect(e.calories, 0);
      expect(e.photoDataUrl, '');
      expect(RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(e.dateKey), isTrue);
      expect(e.loggedAt, isNotEmpty);
    });

    test('the map has exactly the fields the Firestore rules allow', () {
      expect(sampleEntry().toMap().keys.toSet(), {
        'ownerId',
        'dateKey',
        'mealType',
        'foodName',
        'brand',
        'source',
        'barcode',
        'servingLabel',
        'servings',
        'calories',
        'proteinG',
        'carbsG',
        'fatG',
        'fiberG',
        'sugarG',
        'sodiumMg',
        'photoDataUrl',
        'loggedAt',
      });
    });

    test('an empty or control-only food name becomes "Meal"', () {
      for (final name in ['', '   ', '\x00\x01']) {
        expect(sampleEntry(foodName: name).toMap()['foodName'], 'Meal');
      }
    });

    test('long and unicode names survive, cut at 160 characters', () {
      final longName = '椰浆饭 nasi lemak ' * 40;
      final out = sampleEntry(foodName: longName).toMap()['foodName'] as String;
      expect(out.length, 160);
      expect(out.startsWith('椰浆饭'), isTrue);
      const rtl = 'شاورما دجاج';
      expect(sampleEntry(foodName: rtl).toMap()['foodName'], rtl);
    });

    test('a bad date key, barcode or photo never reaches the map', () {
      final e = MealEntry(
        id: 'x',
        ownerId: 'u1',
        dateKey: '2026-02-31',
        mealType: MealType.snack,
        foodName: 'Sample',
        source: FoodSource.barcode,
        barcode: '../../x',
        servingLabel: '1',
        servings: 1,
        calories: 1,
        proteinG: 1,
        carbsG: 1,
        fatG: 1,
        photoDataUrl: 'data:image/svg+xml;base64,AAAA',
        loggedAt: '2026-03-10T12:00:00.000Z',
      );
      final map = e.toMap();
      expect(map['dateKey'], isNot('2026-02-31'));
      expect(RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(map['dateKey'] as String), isTrue);
      expect(map['barcode'], '');
      expect(map['photoDataUrl'], '');
    });

    test('every meal type and source round-trips by id', () {
      for (final mt in MealType.values) {
        for (final src in FoodSource.values) {
          final e = MealEntry.fromMap('x', {'mealType': mt.id, 'source': src.id});
          expect(e.mealType, mt);
          expect(e.source, src);
        }
      }
    });
  });

  group('BodyMetric', () {
    const bounds = <String, (double, double)>{
      'weightKg': (25, 300),
      'bodyFatPct': (0, 75),
      'leanBodyMassKg': (0, 200),
      'bmi': (0, 80),
      'bmrKcal': (0, 6000),
      'heightCm': (0, 260),
      'activeCaloriesKcal': (0, 10000),
    };

    test('toMap and fromMap clamp hostile numbers in every field', () {
      for (final n in _hostileNumbers) {
        final metric = BodyMetric(
          id: 'm',
          ownerId: 'u1',
          dateKey: '2026-03-10',
          weightKg: n.toDouble(),
          bodyFatPct: n.toDouble(),
          leanBodyMassKg: n.toDouble(),
          bmi: n.toDouble(),
          bmrKcal: n.toDouble(),
          heightCm: n.toDouble(),
          activeCaloriesKcal: n.toDouble(),
          steps: n.isFinite ? n.clamp(-1e15, 1e15).toInt() : 0,
          source: 'manual',
          recordedAt: '2026-03-10T12:00:00.000Z',
        );
        final map = metric.toMap();
        bounds.forEach((field, b) {
          _expectInRange(map[field], b.$1, b.$2, '$field for $n');
        });
        _expectInRange(map['steps'], 0, 150000, 'steps for $n');
        expect(map['steps'], isA<int>());

        final back = BodyMetric.fromMap('m', {
          for (final f in bounds.keys) f: n,
          'steps': n,
        }).toMap();
        bounds.forEach((field, b) {
          _expectInRange(back[field], b.$1, b.$2, '$field for $n (read)');
        });
        _expectInRange(back['steps'], 0, 150000, 'steps for $n (read)');
      }
    });

    test('source is one of two values, whatever is supplied', () {
      BodyMetric m(String source) => BodyMetric(
        id: 'm',
        ownerId: 'u1',
        dateKey: '2026-03-10',
        weightKg: 70,
        source: source,
        recordedAt: '2026-03-10T12:00:00.000Z',
      );
      expect(m('health_connect').toMap()['source'], 'health_connect');
      expect(m('manual').toMap()['source'], 'manual');
      expect(m('apple_health').toMap()['source'], 'manual');
      expect(m('').toMap()['source'], 'manual');
      expect(BodyMetric.fromMap('m', {'source': 'HEALTH_CONNECT'}).source, 'manual');
      expect(BodyMetric.fromMap('m', {'source': 7}).source, 'manual');
    });

    test('a missing weight reads as the documented fallback', () {
      expect(BodyMetric.fromMap('m', {}).weightKg, 70);
    });
  });

  group('MacroAlert', () {
    MacroAlert alert({
      String scope = 'daily',
      String nutrient = 'calories',
      String severity = 'warning',
      String message = 'm',
      double current = 1,
      double target = 2,
      String createdAt = '2026-03-10T12:00:00.000Z',
    }) => MacroAlert(
      id: 'a',
      ownerId: 'u1',
      dateKey: '2026-03-10',
      scope: scope,
      nutrient: nutrient,
      severity: severity,
      message: message,
      currentValue: current,
      targetValue: target,
      createdAt: createdAt,
    );

    test('allowed scope, nutrient and severity values pass through', () {
      for (final s in ['daily', 'weekly', 'reminder']) {
        expect(alert(scope: s).toMap()['scope'], s);
      }
      for (final n in ['calories', 'protein', 'carbs', 'fat', 'water']) {
        expect(alert(nutrient: n).toMap()['nutrient'], n);
      }
      for (final s in ['warning', 'exceeded', 'reminder']) {
        expect(alert(severity: s).toMap()['severity'], s);
      }
    });

    test('unknown scope, nutrient and severity fall back to safe values', () {
      final map = alert(scope: 'monthly', nutrient: 'sugar', severity: 'critical').toMap();
      expect(map['scope'], 'daily');
      expect(map['nutrient'], 'calories');
      expect(map['severity'], 'warning');
      final read = MacroAlert.fromMap('a', {'scope': 1, 'nutrient': null, 'severity': 'x'});
      expect(read.scope, 'daily');
      expect(read.nutrient, 'calories');
      expect(read.severity, 'warning');
    });

    test('message is 1 to 240 characters', () {
      expect(alert(message: '').toMap()['message'], 'Macro alert');
      expect((alert(message: 'x' * 1000).toMap()['message'] as String).length, 240);
    });

    test('values are clamped to 0..100000', () {
      for (final n in _hostileNumbers) {
        final map = alert(current: n.toDouble(), target: n.toDouble()).toMap();
        _expectInRange(map['currentValue'], 0, 100000, 'currentValue for $n');
        _expectInRange(map['targetValue'], 0, 100000, 'targetValue for $n');
      }
    });

    test('createdAt is always a valid ISO time in the map', () {
      final iso = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}.*$');
      expect(iso.hasMatch(alert(createdAt: 'garbage').toMap()['createdAt'] as String), isTrue);
      expect(alert().toMap()['createdAt'], '2026-03-10T12:00:00.000Z');
    });

    test('dismissed defaults to false and round-trips', () {
      expect(MacroAlert.fromMap('a', {}).dismissed, isFalse);
      expect(MacroAlert.fromMap('a', {'dismissed': true}).dismissed, isTrue);
    });
  });

  group('FoodItem as a saved food', () {
    test('toCustomFoodMap clamps hostile numbers', () {
      for (final n in _hostileNumbers) {
        final v = n.toDouble();
        final map = FoodItem(
          id: 'f',
          name: 'Sample',
          source: FoodSource.custom,
          servingLabel: '1',
          servingGrams: v,
          calories: v,
          proteinG: v,
          carbsG: v,
          fatG: v,
          fiberG: v,
          sugarG: v,
          sodiumMg: v,
        ).toCustomFoodMap('u1');
        _expectInRange(map['servingGrams'], 0, 5000, 'servingGrams for $n');
        _expectInRange(map['calories'], 0, 10000, 'calories for $n');
        _expectInRange(map['proteinG'], 0, 1000, 'proteinG for $n');
        _expectInRange(map['carbsG'], 0, 2000, 'carbsG for $n');
        _expectInRange(map['fatG'], 0, 1000, 'fatG for $n');
        _expectInRange(map['fiberG'], 0, 300, 'fiberG for $n');
        _expectInRange(map['sugarG'], 0, 500, 'sugarG for $n');
        _expectInRange(map['sodiumMg'], 0, 30000, 'sodiumMg for $n');
      }
    });

    test('saved source is limited to the three the rules allow', () {
      String src(FoodSource s) =>
          sampleFood(source: s).toCustomFoodMap('u1')['source'] as String;
      expect(src(FoodSource.sgFoodId), 'sg_food_id');
      expect(src(FoodSource.openFoodFacts), 'open_food_facts');
      expect(src(FoodSource.custom), 'custom');
      expect(src(FoodSource.photo), 'custom');
      expect(src(FoodSource.barcode), 'custom');
    });

    test('empty text gets its documented fallback', () {
      final map = const FoodItem(
        id: 'f',
        name: ' ',
        category: '',
        source: FoodSource.custom,
        servingLabel: '',
        calories: 1,
        proteinG: 1,
        carbsG: 1,
        fatG: 1,
      ).toCustomFoodMap('u1');
      expect(map['name'], 'Unnamed Food');
      expect(map['category'], 'General');
      expect(map['servingLabel'], '1 serving');
    });

    test('round trip keeps name, barcode and macros', () {
      final item = sampleFood(barcode: '8888021200018', fiberG: 3, sugarG: 4, sodiumMg: 120);
      final back = FoodItem.fromCustomFoodMap('doc1', item.toCustomFoodMap('u1'));
      expect(back.id, 'doc1');
      expect(back.name, item.name);
      expect(back.barcode, item.barcode);
      expect(back.calories, item.calories);
      expect(back.proteinG, item.proteinG);
      expect(back.carbsG, item.carbsG);
      expect(back.fatG, item.fatG);
      expect(back.fiberG, 3);
      expect(back.sugarG, 4);
      expect(back.sodiumMg, 120);
    });

    test('fromCustomFoodMap of an empty document is safe', () {
      final f = FoodItem.fromCustomFoodMap('doc1', {});
      expect(f.name, 'Food');
      expect(f.servingLabel, '1 serving');
      expect(f.servingGrams, 100);
      expect(f.calories, 0);
      expect(f.source, FoodSource.custom);
    });
  });

  group('MacroTotals', () {
    test('no entries gives all zeros', () {
      final t = MacroTotals.fromEntries(const []);
      expect([t.calories, t.proteinG, t.carbsG, t.fatG, t.fiberG, t.sugarG, t.sodiumMg],
          everyElement(0));
    });

    test('one entry is its own total', () {
      final t = MacroTotals.fromEntries([sampleEntry()]);
      expect(t.calories, 400);
      expect(t.proteinG, 20);
      expect(t.carbsG, 50);
      expect(t.fatG, 10);
    });

    test('sums fractional values without drifting visibly', () {
      final t = MacroTotals.fromEntries([
        for (var i = 0; i < 10; i++) sampleEntry(id: 'e$i', calories: 0.1, proteinG: 0.1),
      ]);
      expect(t.calories, closeTo(1.0, 1e-9));
      expect(t.proteinG, closeTo(1.0, 1e-9));
    });

    test('five thousand entries are summed quickly and exactly', () {
      final entries = [
        for (var i = 0; i < 5000; i++) sampleEntry(id: 'e$i', calories: 100, proteinG: 5),
      ];
      final watch = Stopwatch()..start();
      final t = MacroTotals.fromEntries(entries);
      watch.stop();
      expect(t.calories, 500000);
      expect(t.proteinG, 25000);
      expect(watch.elapsedMilliseconds, lessThan(500));
    });
  });
}
