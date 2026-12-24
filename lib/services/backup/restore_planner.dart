import '../../models/nutrition_models.dart';
import 'backup_data_source.dart';
import 'backup_snapshot.dart';

/// The records a restore would write, and where they came from.
class RestorePlan {
  const RestorePlan({
    required this.backupChecksum,
    required this.backupCreatedAtUtc,
    this.profile,
    this.meals = const [],
    this.hydration = const [],
    this.bodyMetrics = const [],
    this.savedFoods = const [],
  });

  final String backupChecksum;
  final String backupCreatedAtUtc;
  final UserProfile? profile;
  final List<MealEntry> meals;
  final List<HydrationRecord> hydration;
  final List<BodyMetric> bodyMetrics;
  final List<FoodItem> savedFoods;

  int get total =>
      (profile == null ? 0 : 1) +
      meals.length +
      hydration.length +
      bodyMetrics.length +
      savedFoods.length;

  bool get isEmpty => total == 0;

  /// The earliest and latest day (YYYY-MM-DD) among the dated records, or
  /// null when the plan has none.
  ({String first, String last})? get dateRange {
    final days = [
      for (final meal in meals) meal.dateKey,
      for (final day in hydration) day.dateKey,
      for (final metric in bodyMetrics) metric.dateKey,
    ]..sort();
    return days.isEmpty ? null : (first: days.first, last: days.last);
  }
}

/// Works out which records in a backup should be written to an account.
///
/// Rules, all by record id and with timestamps compared in UTC:
///  * a record the account lacks is restored;
///  * a record both sides have is restored only when the backup's copy is
///    strictly newer; on equal or unreadable times the account's copy stays;
///  * anything in the backup's `deleted` list, or deleted on this device
///    since, is never restored;
///  * a record whose id does not belong to this account is never restored.
///
/// A meal's time is the moment it was logged and cannot change (the
/// Firestore rules forbid it), so a meal both sides have is always left
/// alone. A saved food carries no time, so it is restored only when missing.
class RestorePlanner {
  RestorePlanner._();

  static RestorePlan plan({
    required BackupSnapshot backup,
    required AccountRecords account,
    required String ownerId,
    Set<String> deletedOnDevice = const {},
  }) {
    final deleted = {...backup.deletedKeys, ...deletedOnDevice};
    bool restorable(String collection, String id) =>
        id.startsWith('${ownerId}_') &&
        !deleted.contains(BackupTombstone.keyFor(collection, id));

    final mealIds = {for (final meal in account.meals) meal.id};
    final foodIds = {for (final food in account.savedFoods) food.id};
    final metricsById = {for (final metric in account.bodyMetrics) metric.id: metric};
    final waterByDate = {for (final day in account.hydration) day.dateKey: day};

    final accountProfile = account.profile;
    final backupProfile = backup.profile;
    final restoreProfile = backupProfile != null &&
        (accountProfile == null ||
            BackupTime.isLater(backupProfile.updatedAt, accountProfile.updatedAt));

    return RestorePlan(
      backupChecksum: backup.checksum,
      backupCreatedAtUtc: backup.createdAtUtc,
      profile: restoreProfile ? backupProfile : null,
      meals: [
        for (final meal in backup.meals)
          if (restorable(BackupCollection.meals, meal.id) && !mealIds.contains(meal.id))
            meal,
      ],
      hydration: [
        for (final day in backup.hydration)
          if (_restoreWater(day, waterByDate[day.dateKey])) day,
      ],
      bodyMetrics: [
        for (final metric in backup.bodyMetrics)
          if (restorable(BackupCollection.bodyMetrics, metric.id) &&
              _restoreMetric(metric, metricsById[metric.id]))
            metric,
      ],
      savedFoods: [
        for (final food in backup.savedFoods)
          if (restorable(BackupCollection.savedFoods, food.id) &&
              !foodIds.contains(food.id))
            food,
      ],
    );
  }

  static bool _restoreWater(HydrationRecord backup, HydrationRecord? account) {
    if (account == null) return backup.waterMl > 0;
    return backup.waterMl != account.waterMl &&
        BackupTime.isLater(backup.updatedAt, account.updatedAt);
  }

  static bool _restoreMetric(BodyMetric backup, BodyMetric? account) {
    if (account == null) return true;
    // A metric's day cannot change once written.
    return backup.dateKey == account.dateKey &&
        BackupTime.isLater(backup.recordedAt, account.recordedAt);
  }
}
