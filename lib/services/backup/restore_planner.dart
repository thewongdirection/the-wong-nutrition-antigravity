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
///  * a backup that belongs to another account is refused whole
///    ([belongsTo]): nothing in it is restored, its profile and water
///    included;
///  * a record the account lacks is restored;
///  * a record both sides have is restored only when the backup's copy is
///    strictly newer, and not stamped later than the backup itself
///    ([BackupTime.isLater]); on equal or unreadable times the account's
///    copy stays;
///  * anything in the backup's `deleted` list, or known to be deleted from
///    another backup or on this device, is never restored; a day's water
///    recorded as deleted is not restored while the account has no water
///    for that day;
///  * a record whose id does not belong to this account is never restored.
///
/// A meal's time is the moment it was logged and cannot change (the
/// Firestore rules forbid it), so a meal both sides have is always left
/// alone. A saved food carries no time, so it is restored only when missing.
class RestorePlanner {
  RestorePlanner._();

  /// Whether [backup] may be restored into the account [ownerId] at all.
  ///
  /// A backup's profile names its account. One without a profile, or
  /// written with cloud sync off (no account id in the profile), is judged
  /// by its records: it is another account's when it holds meals, body
  /// metrics or saved foods and none of them is this account's.
  static bool belongsTo(BackupSnapshot backup, String ownerId) {
    final profileOwner = backup.profile?.ownerId ?? '';
    if (profileOwner.isNotEmpty) return profileOwner == ownerId;
    final ids = _recordIds(backup.meals, backup.bodyMetrics, backup.savedFoods);
    return ids.isEmpty || ids.any((id) => _isOwnedBy(id, ownerId));
  }

  /// Whether [backup] is known to have been made from the account
  /// [ownerId]: its profile names that account or, when it names none, one
  /// of its meals, body metrics or saved foods is that account's. Stricter
  /// than [belongsTo], which lets a backup that names nobody through.
  static bool isMadeFrom(BackupSnapshot backup, String ownerId) {
    final profileOwner = backup.profile?.ownerId ?? '';
    if (profileOwner.isNotEmpty) return profileOwner == ownerId;
    return _recordIds(backup.meals, backup.bodyMetrics, backup.savedFoods)
        .any((id) => _isOwnedBy(id, ownerId));
  }

  /// Whether [account] already holds a meal, body metric or saved food
  /// that is in [backup]: the account is the one the backup was made from,
  /// still in use, not a new or emptied one.
  static bool continuesFrom(BackupSnapshot backup, AccountRecords account) {
    final inBackup = _recordIds(backup.meals, backup.bodyMetrics, backup.savedFoods);
    return _recordIds(account.meals, account.bodyMetrics, account.savedFoods)
        .any(inBackup.contains);
  }

  /// The records [backup] holds for the account [ownerId] that a restore
  /// could ever bring in: none when the backup is another account's, and
  /// otherwise its own records less those in the backup's `deleted` list
  /// or in [deletedOnDevice], and less days with no water.
  static AccountRecords held({
    required BackupSnapshot backup,
    required String ownerId,
    Set<String> deletedOnDevice = const {},
  }) {
    if (!belongsTo(backup, ownerId)) return const AccountRecords();
    final deleted = {...backup.deletedKeys, ...deletedOnDevice};
    bool kept(String collection, String id) =>
        _isOwnedBy(id, ownerId) && !deleted.contains(BackupTombstone.keyFor(collection, id));
    return AccountRecords(
      profile: backup.profile,
      meals: [
        for (final meal in backup.meals)
          if (kept(BackupCollection.meals, meal.id)) meal,
      ],
      hydration: [
        for (final day in backup.hydration)
          if (day.waterMl > 0 &&
              !deleted.contains(BackupTombstone.hydrationKeyFor(ownerId, day.dateKey)))
            day,
      ],
      bodyMetrics: [
        for (final metric in backup.bodyMetrics)
          if (kept(BackupCollection.bodyMetrics, metric.id)) metric,
      ],
      savedFoods: [
        for (final food in backup.savedFoods)
          if (kept(BackupCollection.savedFoods, food.id)) food,
      ],
    );
  }

  /// The plan for restoring [backup] into [account].
  ///
  /// [deletedOnDevice] holds the keys ([BackupTombstone.key]) of records
  /// this device knows to be deleted: its own deletions and those listed
  /// in other backup files it has read.
  /// With [absentMeansDeleted], a record the account lacks is taken to
  /// have been deleted from it and is left out; only newer copies of
  /// records the account still holds are planned.
  static RestorePlan plan({
    required BackupSnapshot backup,
    required AccountRecords account,
    required String ownerId,
    Set<String> deletedOnDevice = const {},
    bool absentMeansDeleted = false,
  }) {
    if (!belongsTo(backup, ownerId)) {
      return RestorePlan(
        backupChecksum: backup.checksum,
        backupCreatedAtUtc: backup.createdAtUtc,
      );
    }
    final deleted = {...backup.deletedKeys, ...deletedOnDevice};
    bool restorable(String collection, String id) =>
        _isOwnedBy(id, ownerId) &&
        !deleted.contains(BackupTombstone.keyFor(collection, id));
    bool newer(String backupTime, String accountTime) =>
        BackupTime.isLater(backupTime, accountTime, writtenAt: backup.createdAtUtc);

    final mealIds = {for (final meal in account.meals) meal.id};
    final foodIds = {for (final food in account.savedFoods) food.id};
    final metricsById = {for (final metric in account.bodyMetrics) metric.id: metric};
    final waterByDate = {for (final day in account.hydration) day.dateKey: day};

    final accountProfile = account.profile;
    final backupProfile = backup.profile;
    final restoreProfile = backupProfile != null &&
        (accountProfile == null
            ? !absentMeansDeleted
            : newer(backupProfile.updatedAt, accountProfile.updatedAt));

    bool restoreWater(HydrationRecord day) {
      final current = waterByDate[day.dateKey];
      if (current == null) {
        return !absentMeansDeleted &&
            day.waterMl > 0 &&
            !deleted.contains(BackupTombstone.hydrationKeyFor(ownerId, day.dateKey));
      }
      return day.waterMl != current.waterMl && newer(day.updatedAt, current.updatedAt);
    }

    bool restoreMetric(BodyMetric metric) {
      final current = metricsById[metric.id];
      if (current == null) return !absentMeansDeleted;
      // A metric's day cannot change once written.
      return metric.dateKey == current.dateKey && newer(metric.recordedAt, current.recordedAt);
    }

    return RestorePlan(
      backupChecksum: backup.checksum,
      backupCreatedAtUtc: backup.createdAtUtc,
      profile: restoreProfile ? backupProfile : null,
      meals: [
        if (!absentMeansDeleted)
          for (final meal in backup.meals)
            if (restorable(BackupCollection.meals, meal.id) && !mealIds.contains(meal.id))
              meal,
      ],
      hydration: [
        for (final day in backup.hydration)
          if (restoreWater(day)) day,
      ],
      bodyMetrics: [
        for (final metric in backup.bodyMetrics)
          if (restorable(BackupCollection.bodyMetrics, metric.id) && restoreMetric(metric))
            metric,
      ],
      savedFoods: [
        if (!absentMeansDeleted)
          for (final food in backup.savedFoods)
            if (restorable(BackupCollection.savedFoods, food.id) &&
                !foodIds.contains(food.id))
              food,
      ],
    );
  }

  static bool _isOwnedBy(String id, String ownerId) => id.startsWith('${ownerId}_');

  static Set<String> _recordIds(
    List<MealEntry> meals,
    List<BodyMetric> metrics,
    List<FoodItem> foods,
  ) =>
      {
        for (final meal in meals) meal.id,
        for (final metric in metrics) metric.id,
        for (final food in foods) food.id,
      };
}
