import 'backup_data_source.dart';
import 'drive_backup_client.dart';
import 'restore_planner.dart';
import 'restore_service.dart';

/// How many records of each kind one place holds, and the days they cover.
class PastDataCounts {
  const PastDataCounts({
    this.meals = 0,
    this.waterDays = 0,
    this.bodyMetrics = 0,
    this.savedFoods = 0,
    this.alerts = 0,
    this.hasProfile = false,
    this.firstDay,
    this.lastDay,
  });

  /// Counts [records]. A day with no water is not counted.
  factory PastDataCounts.of(AccountRecords records, {int alerts = 0}) {
    final water = [
      for (final day in records.hydration)
        if (day.waterMl > 0) day.dateKey,
    ];
    final days = [
      for (final meal in records.meals) meal.dateKey,
      ...water,
      for (final metric in records.bodyMetrics) metric.dateKey,
    ]..sort();
    return PastDataCounts(
      meals: records.meals.length,
      waterDays: water.length,
      bodyMetrics: records.bodyMetrics.length,
      savedFoods: records.savedFoods.length,
      alerts: alerts,
      hasProfile: records.profile != null,
      firstDay: days.firstOrNull,
      lastDay: days.lastOrNull,
    );
  }

  final int meals;
  final int waterDays;
  final int bodyMetrics;
  final int savedFoods;

  /// Alerts are kept in the account only, never in a backup.
  final int alerts;

  /// Whether a profile with goals has been saved.
  final bool hasProfile;

  /// The earliest and latest day (YYYY-MM-DD) among the dated records.
  final String? firstDay;
  final String? lastDay;

  /// Meals, days of water, body measurements and saved foods.
  int get records => meals + waterDays + bodyMetrics + savedFoods;

  /// Whether this counts as past data. A profile or an alert by itself
  /// does not: every account that has opened the app may have those.
  bool get hasRecords => records > 0;

  /// Whether there is anything at all for "Start fresh" to remove.
  bool get hasAnything => hasRecords || alerts > 0 || hasProfile;
}

/// How the look at the account's Google Drive backup went.
enum DriveCheck {
  /// A backup was read; [DrivePastData.counts] says what it holds.
  found,

  /// There is no backup, or it holds no records for this account.
  none,

  /// The backup in Drive was made from another account. It is not used.
  otherAccount,

  /// There is no Drive token, so Drive was not looked at.
  notConnected,

  /// A backup is there but no copy of it could be read.
  unreadable,

  /// Drive could not be reached: see [DrivePastData.failure].
  failed,

  /// This build has no Google Drive (cloud sync is off).
  unavailable,
}

/// What the account's Google Drive backup holds.
class DrivePastData {
  const DrivePastData(
    this.check, {
    this.counts = const PastDataCounts(),
    this.backupCreatedAtUtc,
    this.offer,
    this.failure,
  });

  final DriveCheck check;

  /// The backup's records for this account, less the recorded deletions.
  final PastDataCounts counts;
  final String? backupCreatedAtUtc;

  /// The look this was worked out from, with the full restore plan.
  final RestoreOffer? offer;
  final DriveFailure? failure;

  /// How many records "Restore past data" would bring in from the backup.
  int get toBringIn => offer?.plan?.total ?? 0;

  /// Whether Drive was looked at and gave a definite answer.
  bool get wasChecked =>
      check == DriveCheck.found || check == DriveCheck.none || check == DriveCheck.otherAccount;
}

/// What one look for past data in a signed-in Google account found: in its
/// cloud records and in its Google Drive backup.
class PastDataSummary {
  const PastDataSummary({required this.ownerId, required this.account, required this.drive});

  /// Works the summary out. Changes nothing anywhere.
  ///
  /// [offer] is a full look at Drive ([RestoreService.findOffer]);
  /// [deletedKeys] are the keys of the deletions this device knows of.
  factory PastDataSummary.from({
    required String ownerId,
    required AccountRecords account,
    required int alerts,
    required RestoreOffer offer,
    Set<String> deletedKeys = const {},
  }) =>
      PastDataSummary(
        ownerId: ownerId,
        account: PastDataCounts.of(account, alerts: alerts),
        drive: _drive(ownerId, offer, deletedKeys),
      );

  /// The account the look was made for.
  final String ownerId;
  final PastDataCounts account;
  final DrivePastData drive;

  /// Whether either place holds past data.
  bool get hasPastData => account.hasRecords || drive.counts.hasRecords;

  /// Whether "Start fresh" would remove anything.
  bool get canStartFresh => account.hasAnything || drive.counts.hasRecords;

  static DrivePastData _drive(String ownerId, RestoreOffer offer, Set<String> deletedKeys) {
    switch (offer.kind) {
      case RestoreOfferKind.needsReconnect:
        return const DrivePastData(DriveCheck.notConnected);
      case RestoreOfferKind.unreadable:
        return const DrivePastData(DriveCheck.unreadable);
      case RestoreOfferKind.failed:
        return DrivePastData(DriveCheck.failed, failure: offer.failure);
      case RestoreOfferKind.unavailable:
        return const DrivePastData(DriveCheck.unavailable);
      case RestoreOfferKind.noBackup:
        return const DrivePastData(DriveCheck.none);
      case RestoreOfferKind.available:
      case RestoreOfferKind.upToDate:
        final backup = offer.backup!;
        if (!RestorePlanner.belongsTo(backup, ownerId)) {
          return const DrivePastData(DriveCheck.otherAccount);
        }
        final counts = PastDataCounts.of(RestorePlanner.held(
          backup: backup,
          ownerId: ownerId,
          deletedOnDevice: {...offer.deletedElsewhere, ...deletedKeys},
        ));
        return DrivePastData(
          counts.hasRecords ? DriveCheck.found : DriveCheck.none,
          counts: counts,
          backupCreatedAtUtc: backup.createdAtUtc,
          offer: offer,
        );
    }
  }
}
