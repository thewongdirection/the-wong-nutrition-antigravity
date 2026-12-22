import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

import '../models/nutrition_models.dart';

class HealthSyncOutcome {
  const HealthSyncOutcome({
    required this.success,
    required this.message,
    this.metric,
    this.recommendedProfile,
  });

  final bool success;
  final String message;
  final BodyMetric? metric;
  final UserProfile? recommendedProfile;
}

/// Pure calculator that derives adaptive daily & weekly macro targets from
/// Google Health Connect body composition, weight, BMR, and active energy.
class FitnessGoalCalculator {
  FitnessGoalCalculator._();

  static UserProfile adaptProfileFromMetric({
    required UserProfile current,
    required BodyMetric metric,
  }) {
    final weight = InputSanitizer.clampDouble(metric.weightKg, 35, 250, fallback: 70);
    final leanMass = metric.leanBodyMassKg > 20
        ? metric.leanBodyMassKg
        : (metric.bodyFatPct > 3 && metric.bodyFatPct < 60
            ? weight * (1.0 - metric.bodyFatPct / 100.0)
            : weight * 0.80);

    // Katch-McArdle BMR when Health Connect BMR is unavailable.
    final bmr = metric.bmrKcal > 800
        ? metric.bmrKcal
        : (370 + (21.6 * leanMass));

    // Estimate TDEE using Health Connect active calories or steps activity factor.
    final activeKcal = metric.activeCaloriesKcal > 50
        ? metric.activeCaloriesKcal
        : (metric.steps > 1000 ? metric.steps * 0.045 : 350.0);

    final estimatedTdee = (bmr * 1.15) + activeKcal;
    final targetCalories = InputSanitizer.clampInt(
      estimatedTdee + current.fitnessGoalMode.calorieDelta,
      1200,
      5000,
      fallback: current.dailyCalorieGoal,
    );

    // Protein anchored on lean body mass / body weight per fitness goal.
    final proteinBaseKg = leanMass > 30 ? (leanMass * 0.65 + weight * 0.35) : weight;
    final proteinG = InputSanitizer.clampInt(
      proteinBaseKg * current.fitnessGoalMode.proteinPerKg,
      60,
      320,
      fallback: current.dailyProteinGoal,
    );

    // Fat: 26% of calories (minimum 0.7 g/kg for hormonal health).
    final fatFromPct = (targetCalories * 0.26) / 9.0;
    final fatG = InputSanitizer.clampInt(
      fatFromPct < weight * 0.7 ? weight * 0.7 : fatFromPct,
      35,
      180,
      fallback: current.dailyFatGoal,
    );

    // Remaining calories allocated to carbohydrates.
    final remainingKcal = targetCalories - (proteinG * 4) - (fatG * 9);
    final carbsG = InputSanitizer.clampInt(
      remainingKcal / 4.0,
      40,
      650,
      fallback: current.dailyCarbsGoal,
    );

    // Hydration: ~35 ml per kg + extra for active calories.
    final waterMl = InputSanitizer.clampInt(
      (weight * 35) + (activeKcal * 0.6),
      1800,
      5000,
      fallback: current.dailyWaterMlGoal,
    );

    return current.copyWith(
      dailyCalorieGoal: targetCalories,
      dailyProteinGoal: proteinG,
      dailyCarbsGoal: carbsG,
      dailyFatGoal: fatG,
      dailyWaterMlGoal: waterMl,
      weeklyCalorieGoal: targetCalories * 7,
      weeklyProteinGoal: proteinG * 7,
      weeklyCarbsGoal: carbsG * 7,
      weeklyFatGoal: fatG * 7,
    );
  }
}

class HealthConnectService {
  HealthConnectService({Health? health}) : _health = health ?? Health();

  final Health _health;

  static const List<HealthDataType> readTypes = [
    HealthDataType.WEIGHT,
    HealthDataType.BODY_FAT_PERCENTAGE,
    HealthDataType.LEAN_BODY_MASS,
    HealthDataType.BODY_MASS_INDEX,
    HealthDataType.BASAL_ENERGY_BURNED,
    HealthDataType.HEIGHT,
    HealthDataType.ACTIVE_ENERGY_BURNED,
    HealthDataType.STEPS,
  ];

  bool get isNativeAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<HealthSyncOutcome> syncFromGoogleHealth({
    required String ownerId,
    required UserProfile currentProfile,
    double? lastKnownWeightKg,
  }) async {
    if (!isNativeAndroid) {
      return const HealthSyncOutcome(
        success: false,
        message:
            'Google Health Connect runs natively on Android devices. '
            'On Web, tap "+ Log" to record body composition and test adaptive goals.',
      );
    }

    try {
      await _health.configure();
      final available = await _health.isHealthConnectAvailable();
      if (!available) {
        return const HealthSyncOutcome(
          success: false,
          message:
              'Google Health Connect is not installed or enabled on this Android device.',
        );
      }

      final permissions = List<HealthDataAccess>.filled(
        readTypes.length,
        HealthDataAccess.READ,
      );
      final granted = await _health.requestAuthorization(
        readTypes,
        permissions: permissions,
      );
      if (!granted) {
        return const HealthSyncOutcome(
          success: false,
          message:
              'Health Connect read permission was not granted. Enable permissions in Health Connect settings.',
        );
      }

      final now = DateTime.now();
      final thirtyDaysAgo = now.subtract(const Duration(days: 30));
      final startOfDay = DateTime(now.year, now.month, now.day);

      final bodyPoints = await _health.getHealthDataFromTypes(
        types: const [
          HealthDataType.WEIGHT,
          HealthDataType.BODY_FAT_PERCENTAGE,
          HealthDataType.LEAN_BODY_MASS,
          HealthDataType.BODY_MASS_INDEX,
          HealthDataType.BASAL_ENERGY_BURNED,
          HealthDataType.HEIGHT,
        ],
        startTime: thirtyDaysAgo,
        endTime: now,
      );

      final activityPoints = await _health.getHealthDataFromTypes(
        types: const [HealthDataType.ACTIVE_ENERGY_BURNED],
        startTime: startOfDay,
        endTime: now,
      );

      final steps = await _health.getTotalStepsInInterval(startOfDay, now);

      double? latestOf(HealthDataType type) {
        final matching = bodyPoints.where((p) => p.type == type).toList()
          ..sort((a, b) => b.dateTo.compareTo(a.dateTo));
        if (matching.isEmpty) return null;
        final val = matching.first.value;
        if (val is NumericHealthValue) return val.numericValue.toDouble();
        return null;
      }

      double sumOf(HealthDataType type) {
        double sum = 0;
        for (final p in activityPoints.where((p) => p.type == type)) {
          final val = p.value;
          if (val is NumericHealthValue) sum += val.numericValue.toDouble();
        }
        return sum;
      }

      final weightKg = latestOf(HealthDataType.WEIGHT);
      var bodyFatPct = latestOf(HealthDataType.BODY_FAT_PERCENTAGE) ?? 0;
      if (bodyFatPct > 0 && bodyFatPct <= 1.0) {
        bodyFatPct = bodyFatPct * 100.0;
      }
      var heightCm = latestOf(HealthDataType.HEIGHT) ?? 0;
      if (heightCm > 0 && heightCm < 3.0) {
        heightCm = heightCm * 100.0;
      }
      final effectiveWeight = weightKg ?? lastKnownWeightKg;
      final leanMassKg = latestOf(HealthDataType.LEAN_BODY_MASS) ??
          ((effectiveWeight != null && bodyFatPct > 0)
              ? effectiveWeight * (1 - bodyFatPct / 100)
              : 0);
      final bmi = latestOf(HealthDataType.BODY_MASS_INDEX) ??
          ((effectiveWeight != null && heightCm > 100)
              ? effectiveWeight / ((heightCm / 100) * (heightCm / 100))
              : 0);
      final bmr = latestOf(HealthDataType.BASAL_ENERGY_BURNED) ?? 0;
      final activeKcal = sumOf(HealthDataType.ACTIVE_ENERGY_BURNED);

      if (effectiveWeight == null && bodyFatPct == 0 && activeKcal == 0 && steps == 0) {
        return const HealthSyncOutcome(
          success: false,
          message:
              'Connected to Health Connect, but no recent weight, body composition, or activity records were found in the last 30 days.',
        );
      }

      final todayKey = InputSanitizer.formatDateKey(now);
      final safeUid = InputSanitizer.cleanText(ownerId, maxLength: 128, fallback: 'local');
      final metric = BodyMetric(
        id: '${safeUid}_hc_$todayKey',
        ownerId: ownerId,
        dateKey: todayKey,
        weightKg: effectiveWeight ?? currentProfile.targetWeightKg,
        bodyFatPct: bodyFatPct,
        leanBodyMassKg: leanMassKg,
        bmi: bmi,
        bmrKcal: bmr,
        heightCm: heightCm,
        activeCaloriesKcal: activeKcal,
        steps: steps,
        source: 'health_connect',
        recordedAt: now.toUtc().toIso8601String(),
      );

      final recommended = currentProfile.healthConnectAutoAdapt
          ? FitnessGoalCalculator.adaptProfileFromMetric(
              current: currentProfile,
              metric: metric,
            )
          : null;

      return HealthSyncOutcome(
        success: true,
        message: 'Synced weight, body composition & activity from Google Health Connect.',
        metric: metric,
        recommendedProfile: recommended,
      );
    } catch (_) {
      return const HealthSyncOutcome(
        success: false,
        message: 'Unable to complete Health Connect sync right now. Check permissions and try again.',
      );
    }
  }
}
