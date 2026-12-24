// FitnessGoalCalculator: the formula table in docs/ARCHITECTURE.md section 4.
// Expected numbers below are worked out from that table, not from the code.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/health_connect_service.dart';

BodyMetric _metric({
  double weightKg = 70,
  double bodyFatPct = 0,
  double leanBodyMassKg = 0,
  double bmrKcal = 0,
  double activeCaloriesKcal = 0,
  int steps = 0,
}) => BodyMetric(
  id: 'm',
  ownerId: 'u1',
  dateKey: '2026-03-10',
  weightKg: weightKg,
  bodyFatPct: bodyFatPct,
  leanBodyMassKg: leanBodyMassKg,
  bmrKcal: bmrKcal,
  activeCaloriesKcal: activeCaloriesKcal,
  steps: steps,
  source: 'manual',
  recordedAt: '2026-03-10T12:00:00.000Z',
);

UserProfile _profile(FitnessGoalMode mode) =>
    UserProfile.defaults().copyWith(fitnessGoalMode: mode);

UserProfile _adapt(BodyMetric metric, [FitnessGoalMode mode = FitnessGoalMode.maintain]) =>
    FitnessGoalCalculator.adaptProfileFromMetric(current: _profile(mode), metric: metric);

/// The documented formulas, written out independently of the app.
({int kcal, int protein, int fat, int carbs, int water}) _expected({
  required double weight,
  required double leanMass,
  required double bmr,
  required double activeKcal,
  required FitnessGoalMode mode,
}) {
  final tdee = bmr * 1.15 + activeKcal;
  final kcal = (tdee + mode.calorieDelta).round().clamp(1200, 5000);
  final proteinBase = leanMass > 30 ? leanMass * 0.65 + weight * 0.35 : weight;
  final protein = (proteinBase * mode.proteinPerKg).round().clamp(60, 320);
  final fat = math.max(kcal * 0.26 / 9.0, weight * 0.7).round().clamp(35, 180);
  final carbs = ((kcal - protein * 4 - fat * 9) / 4.0).round().clamp(40, 650);
  final water = (weight * 35 + activeKcal * 0.6).round().clamp(1800, 5000);
  return (kcal: kcal, protein: protein, fat: fat, carbs: carbs, water: water);
}

void _expectMatches(
  UserProfile got,
  ({int kcal, int protein, int fat, int carbs, int water}) want,
) {
  expect(got.dailyCalorieGoal, want.kcal, reason: 'calories');
  expect(got.dailyProteinGoal, want.protein, reason: 'protein');
  expect(got.dailyFatGoal, want.fat, reason: 'fat');
  expect(got.dailyCarbsGoal, want.carbs, reason: 'carbs');
  expect(got.dailyWaterMlGoal, want.water, reason: 'water');
}

void main() {
  group('lean body mass', () {
    test('uses the synced value when it is above 20 kg', () {
      // lean 55 -> BMR 370 + 21.6*55 = 1558
      final got = _adapt(_metric(weightKg: 70, leanBodyMassKg: 55, bodyFatPct: 40));
      _expectMatches(
        got,
        _expected(
          weight: 70,
          leanMass: 55,
          bmr: 1558,
          activeKcal: 350,
          mode: FitnessGoalMode.maintain,
        ),
      );
    });

    test('derives it from body fat when body fat is between 3 and 60', () {
      // 80 kg at 25% -> lean 60 -> BMR 1666
      final got = _adapt(_metric(weightKg: 80, bodyFatPct: 25));
      _expectMatches(
        got,
        _expected(
          weight: 80,
          leanMass: 60,
          bmr: 370 + 21.6 * 60,
          activeKcal: 350,
          mode: FitnessGoalMode.maintain,
        ),
      );
    });

    test('falls back to 80% of weight when body fat is out of range', () {
      for (final bf in [0.0, 3.0, 60.0, 75.0, -5.0]) {
        final got = _adapt(_metric(weightKg: 80, bodyFatPct: bf));
        _expectMatches(
          got,
          _expected(
            weight: 80,
            leanMass: 64,
            bmr: 370 + 21.6 * 64,
            activeKcal: 350,
            mode: FitnessGoalMode.maintain,
          ),
        );
      }
    });

    test('a synced lean mass of exactly 20 kg is ignored', () {
      final got = _adapt(_metric(weightKg: 80, leanBodyMassKg: 20));
      _expectMatches(
        got,
        _expected(
          weight: 80,
          leanMass: 64,
          bmr: 370 + 21.6 * 64,
          activeKcal: 350,
          mode: FitnessGoalMode.maintain,
        ),
      );
    });
  });

  group('BMR', () {
    test('uses the synced BMR when it is above 800', () {
      final got = _adapt(_metric(weightKg: 70, bmrKcal: 1700));
      expect(got.dailyCalorieGoal, (1700 * 1.15 + 350).round());
    });

    test('a synced BMR of exactly 800 is ignored in favour of Katch-McArdle', () {
      final got = _adapt(_metric(weightKg: 70, bmrKcal: 800));
      expect(got.dailyCalorieGoal, ((370 + 21.6 * 56) * 1.15 + 350).round());
    });
  });

  group('active calories', () {
    test('uses synced active calories when above 50', () {
      final got = _adapt(_metric(weightKg: 70, bmrKcal: 1600, activeCaloriesKcal: 500));
      expect(got.dailyCalorieGoal, (1600 * 1.15 + 500).round());
    });

    test('exactly 50 is ignored; steps above 1000 are used at 0.045 kcal each', () {
      final got = _adapt(
        _metric(weightKg: 70, bmrKcal: 1600, activeCaloriesKcal: 50, steps: 10000),
      );
      expect(got.dailyCalorieGoal, (1600 * 1.15 + 450).round());
    });

    test('exactly 1000 steps falls back to 350 kcal', () {
      final got = _adapt(_metric(weightKg: 70, bmrKcal: 1600, steps: 1000));
      expect(got.dailyCalorieGoal, (1600 * 1.15 + 350).round());
    });

    test('no activity data falls back to 350 kcal', () {
      final got = _adapt(_metric(weightKg: 70, bmrKcal: 1600));
      expect(got.dailyCalorieGoal, (1600 * 1.15 + 350).round());
    });
  });

  group('fitness goal mode', () {
    for (final mode in FitnessGoalMode.values) {
      test('${mode.id}: every target follows the documented formula', () {
        final got = _adapt(
          _metric(weightKg: 82, bodyFatPct: 22, activeCaloriesKcal: 480),
          mode,
        );
        _expectMatches(
          got,
          _expected(
            weight: 82,
            leanMass: 82 * 0.78,
            bmr: 370 + 21.6 * (82 * 0.78),
            activeKcal: 480,
            mode: mode,
          ),
        );
      });
    }

    test('calorie targets are ordered cut < recomp < maintain < lean bulk', () {
      final m = _metric(weightKg: 75, bodyFatPct: 18, activeCaloriesKcal: 400);
      final cut = _adapt(m, FitnessGoalMode.cut).dailyCalorieGoal;
      final recomp = _adapt(m, FitnessGoalMode.recomp).dailyCalorieGoal;
      final maintain = _adapt(m, FitnessGoalMode.maintain).dailyCalorieGoal;
      final bulk = _adapt(m, FitnessGoalMode.leanBulk).dailyCalorieGoal;
      expect(maintain - cut, 350);
      expect(maintain - recomp, 150);
      expect(bulk - maintain, 250);
    });
  });

  group('clamps', () {
    test('calories never go below 1200 or above 5000', () {
      final low = _adapt(_metric(weightKg: 35, bodyFatPct: 59, steps: 0), FitnessGoalMode.cut);
      expect(low.dailyCalorieGoal, greaterThanOrEqualTo(1200));
      final high = _adapt(
        _metric(weightKg: 250, bmrKcal: 6000, activeCaloriesKcal: 10000),
        FitnessGoalMode.leanBulk,
      );
      expect(high.dailyCalorieGoal, 5000);
    });

    test('protein stays within 60 to 320 g', () {
      final low = _adapt(_metric(weightKg: 25), FitnessGoalMode.maintain);
      expect(low.dailyProteinGoal, greaterThanOrEqualTo(60));
      final high = _adapt(_metric(weightKg: 250, leanBodyMassKg: 200), FitnessGoalMode.recomp);
      expect(high.dailyProteinGoal, 320);
    });

    test('fat stays within 35 to 180 g and honours 0.7 g per kg', () {
      final heavy = _adapt(_metric(weightKg: 250, bmrKcal: 900));
      expect(heavy.dailyFatGoal, 175); // 250 * 0.7
      final light = _adapt(_metric(weightKg: 35, bodyFatPct: 30), FitnessGoalMode.cut);
      expect(light.dailyFatGoal, inInclusiveRange(35, 180));
      final huge = _adapt(_metric(weightKg: 300, bmrKcal: 6000, activeCaloriesKcal: 9000));
      expect(huge.dailyFatGoal, inInclusiveRange(35, 180));
    });

    test('carbs never drop below 40 g even when protein and fat use every calorie', () {
      final got = _adapt(
        _metric(weightKg: 150, leanBodyMassKg: 140, bmrKcal: 801, activeCaloriesKcal: 51),
        FitnessGoalMode.cut,
      );
      expect(got.dailyCarbsGoal, 40);
    });

    test('carbs never exceed 650 g', () {
      final got = _adapt(
        _metric(weightKg: 50, bmrKcal: 5000, activeCaloriesKcal: 5000),
        FitnessGoalMode.leanBulk,
      );
      expect(got.dailyCarbsGoal, lessThanOrEqualTo(650));
    });

    test('water stays within 1800 to 5000 ml', () {
      expect(_adapt(_metric(weightKg: 35)).dailyWaterMlGoal, 1800);
      expect(
        _adapt(_metric(weightKg: 200, activeCaloriesKcal: 3000)).dailyWaterMlGoal,
        5000,
      );
      // 70 kg, 350 kcal fallback: 70*35 + 350*0.6 = 2660
      expect(_adapt(_metric(weightKg: 70)).dailyWaterMlGoal, 2660);
    });

    test('weight outside 35 to 250 kg is treated as the nearest bound', () {
      expect(
        _adapt(_metric(weightKg: 10)).dailyCalorieGoal,
        _adapt(_metric(weightKg: 35)).dailyCalorieGoal,
      );
      expect(
        _adapt(_metric(weightKg: 900)).dailyCalorieGoal,
        _adapt(_metric(weightKg: 250)).dailyCalorieGoal,
      );
    });
  });

  group('weekly targets', () {
    test('are always seven times the daily targets', () {
      for (final mode in FitnessGoalMode.values) {
        for (final w in [35.0, 62.5, 90.0, 180.0]) {
          final got = _adapt(_metric(weightKg: w, bodyFatPct: 20), mode);
          expect(got.weeklyCalorieGoal, got.dailyCalorieGoal * 7);
          expect(got.weeklyProteinGoal, got.dailyProteinGoal * 7);
          expect(got.weeklyCarbsGoal, got.dailyCarbsGoal * 7);
          expect(got.weeklyFatGoal, got.dailyFatGoal * 7);
        }
      }
    });

    test('every adapted goal passes the Firestore bounds unchanged', () {
      for (final mode in FitnessGoalMode.values) {
        for (final w in [20.0, 35.0, 70.0, 140.0, 250.0, 400.0]) {
          for (final active in [0.0, 300.0, 9000.0]) {
            final got = _adapt(
              _metric(weightKg: w, bodyFatPct: 20, activeCaloriesKcal: active),
              mode,
            );
            final map = got.toMap();
            expect(map['dailyCalorieGoal'], got.dailyCalorieGoal);
            expect(map['dailyProteinGoal'], got.dailyProteinGoal);
            expect(map['dailyCarbsGoal'], got.dailyCarbsGoal);
            expect(map['dailyFatGoal'], got.dailyFatGoal);
            expect(map['dailyWaterMlGoal'], got.dailyWaterMlGoal);
            expect(map['weeklyCalorieGoal'], got.weeklyCalorieGoal);
            expect(map['weeklyProteinGoal'], got.weeklyProteinGoal);
            expect(map['weeklyCarbsGoal'], got.weeklyCarbsGoal);
            expect(map['weeklyFatGoal'], got.weeklyFatGoal);
          }
        }
      }
    });
  });

  group('bad input', () {
    test('non-finite readings never produce non-finite or out-of-range goals', () {
      const bad = [double.nan, double.infinity, double.negativeInfinity, -1e12, 1e12];
      for (final v in bad) {
        final got = _adapt(
          BodyMetric(
            id: 'm',
            ownerId: 'u1',
            dateKey: '2026-03-10',
            weightKg: v,
            bodyFatPct: v,
            leanBodyMassKg: v,
            bmrKcal: v,
            activeCaloriesKcal: v,
            steps: 0,
            source: 'manual',
            recordedAt: '2026-03-10T12:00:00.000Z',
          ),
        );
        expect(got.dailyCalorieGoal, inInclusiveRange(1200, 5000), reason: '$v');
        expect(got.dailyProteinGoal, inInclusiveRange(60, 320), reason: '$v');
        expect(got.dailyFatGoal, inInclusiveRange(35, 180), reason: '$v');
        expect(got.dailyCarbsGoal, inInclusiveRange(40, 650), reason: '$v');
        expect(got.dailyWaterMlGoal, inInclusiveRange(1800, 5000), reason: '$v');
      }
    });

    test('negative steps count as no steps', () {
      final got = _adapt(_metric(weightKg: 70, bmrKcal: 1600, steps: -5000));
      expect(got.dailyCalorieGoal, (1600 * 1.15 + 350).round());
    });

    test('everything else on the profile is left alone', () {
      final current = UserProfile.defaults(ownerId: 'u1', displayName: 'Sample User').copyWith(
        targetWeightKg: 66,
        dailyStepsGoal: 12345,
        warningThresholdPct: 80,
        reminderHour: 7,
        alertOnProteinExceeded: true,
        healthConnectAutoAdapt: true,
        fitnessGoalMode: FitnessGoalMode.cut,
      );
      final got = FitnessGoalCalculator.adaptProfileFromMetric(
        current: current,
        metric: _metric(weightKg: 70),
      );
      expect(got.ownerId, 'u1');
      expect(got.displayName, 'Sample User');
      expect(got.targetWeightKg, 66);
      expect(got.dailyStepsGoal, 12345);
      expect(got.warningThresholdPct, 80);
      expect(got.reminderHour, 7);
      expect(got.alertOnProteinExceeded, isTrue);
      expect(got.fitnessGoalMode, FitnessGoalMode.cut);
    });
  });

  group('HealthConnectService', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('reads only, and only the eight documented types', () {
      expect(HealthConnectService.readTypes, hasLength(8));
      expect(HealthConnectService.readTypes.toSet(), hasLength(8));
    });

    test('is native only on Android', () {
      final service = HealthConnectService();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(service.isNativeAndroid, isTrue);
      for (final p in [TargetPlatform.iOS, TargetPlatform.macOS, TargetPlatform.windows]) {
        debugDefaultTargetPlatformOverride = p;
        expect(service.isNativeAndroid, isFalse, reason: '$p');
      }
    });

    test('on iOS, sync explains that Health Connect needs Android and changes nothing', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final outcome = await HealthConnectService().syncFromGoogleHealth(
        ownerId: 'u1',
        currentProfile: UserProfile.defaults(),
      );
      expect(outcome.success, isFalse);
      expect(outcome.metric, isNull);
      expect(outcome.recommendedProfile, isNull);
      expect(outcome.message, contains('Android'));
    });

    test('on Android with Health Connect unreachable, sync fails politely', () async {
      // The test host has no Health Connect plugin behind the channel, which
      // is what a phone without the service looks like to the app.
      TestWidgetsFlutterBinding.ensureInitialized();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final outcome = await HealthConnectService().syncFromGoogleHealth(
        ownerId: 'u1',
        currentProfile: UserProfile.defaults(),
      );
      expect(outcome.success, isFalse);
      expect(outcome.metric, isNull);
      expect(outcome.message, isNotEmpty);
    });
  });
}
