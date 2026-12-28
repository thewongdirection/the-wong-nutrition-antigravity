// The summary of past data in a Google account: what its cloud records and
// its Drive backup hold. Pure logic, sample records only.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/backup/backup_data_source.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/past_data_check.dart';
import 'package:the_wong_nutrition/services/backup/restore_planner.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';

import 'support.dart';

RestoreOffer _offerFor(BackupSnapshot backup, AccountRecords account) {
  final plan = RestorePlanner.plan(backup: backup, account: account, ownerId: sampleOwner);
  return RestoreOffer(
    plan.isEmpty ? RestoreOfferKind.upToDate : RestoreOfferKind.available,
    ownerId: sampleOwner,
    backup: backup,
    plan: plan,
  );
}

PastDataSummary _summary({
  AccountRecords account = const AccountRecords(),
  int alerts = 0,
  required RestoreOffer offer,
  Set<String> deletedKeys = const {},
}) => PastDataSummary.from(
  ownerId: sampleOwner,
  account: account,
  alerts: alerts,
  offer: offer,
  deletedKeys: deletedKeys,
);

void main() {
  group('counts', () {
    test('count each kind and give the first and last day', () {
      final counts = PastDataCounts.of(
        AccountRecords(
          profile: sampleProfile(),
          meals: [
            sampleMeal('1', dateKey: '2026-11-03'),
            sampleMeal('2', dateKey: '2026-12-24'),
          ],
          hydration: [sampleWater('2026-12-25', 500)],
          bodyMetrics: [sampleMetric('1', dateKey: '2026-10-30')],
          savedFoods: [sampleFood('1'), sampleFood('2')],
        ),
        alerts: 4,
      );
      expect(
        [counts.meals, counts.waterDays, counts.bodyMetrics, counts.savedFoods, counts.alerts],
        [2, 1, 1, 2, 4],
      );
      expect(counts.records, 6);
      expect(counts.hasProfile, isTrue);
      expect((counts.firstDay, counts.lastDay), ('2026-10-30', '2026-12-25'));
    });

    test('a day with no water is not counted and gives no date', () {
      final counts = PastDataCounts.of(AccountRecords(hydration: [sampleWater('2026-12-20', 0)]));
      expect(counts.waterDays, 0);
      expect(counts.hasRecords, isFalse);
      expect(counts.firstDay, isNull);
    });

    test('a profile or alerts alone are not past data, but can be removed', () {
      final counts = PastDataCounts.of(AccountRecords(profile: sampleProfile()), alerts: 2);
      expect(counts.hasRecords, isFalse);
      expect(counts.hasAnything, isTrue);
      expect(const PastDataCounts().hasAnything, isFalse);
    });
  });

  group('the Drive backup', () {
    final backup = sampleSnapshot(
      profile: sampleProfile(),
      meals: [sampleMeal('1'), sampleMeal('2'), sampleMeal('3')],
      hydration: [sampleWater('2026-12-20', 750)],
      savedFoods: [sampleFood('1')],
    );

    test('found: counts what it holds and how much the account lacks', () {
      final account = AccountRecords(meals: [sampleMeal('1')]);
      final summary = _summary(account: account, offer: _offerFor(backup, account));
      expect(summary.drive.check, DriveCheck.found);
      expect(summary.drive.counts.meals, 3);
      expect(summary.drive.counts.waterDays, 1);
      expect(summary.drive.counts.savedFoods, 1);
      expect(summary.drive.backupCreatedAtUtc, backup.createdAtUtc);
      // 2 meals, 1 day of water, 1 saved food and the profile.
      expect(summary.drive.toBringIn, 5);
      expect(summary.drive.wasChecked, isTrue);
      expect(summary.hasPastData, isTrue);
    });

    test('an account with everything in the backup has nothing to bring in', () {
      final account = AccountRecords(
        profile: sampleProfile(),
        meals: backup.meals,
        hydration: backup.hydration,
        savedFoods: backup.savedFoods,
      );
      final summary = _summary(account: account, offer: _offerFor(backup, account));
      expect(summary.drive.check, DriveCheck.found);
      expect(summary.drive.toBringIn, 0);
    });

    test('recorded deletions are left out; a backup of only those is no past data', () {
      final deleted = {
        for (final meal in backup.meals) BackupTombstone.keyFor(BackupCollection.meals, meal.id),
        BackupTombstone.keyFor(BackupCollection.savedFoods, backup.savedFoods.single.id),
        BackupTombstone.hydrationKeyFor(sampleOwner, '2026-12-20'),
      };
      final summary = _summary(
        offer: _offerFor(backup, const AccountRecords()),
        deletedKeys: deleted,
      );
      expect(summary.drive.check, DriveCheck.none);
      expect(summary.drive.counts.records, 0);
      expect(summary.hasPastData, isFalse);
    });

    test('deletions listed in another copy of the backup are left out too', () {
      final offer = RestoreOffer(
        RestoreOfferKind.available,
        ownerId: sampleOwner,
        backup: backup,
        plan: RestorePlanner.plan(
          backup: backup,
          account: const AccountRecords(),
          ownerId: sampleOwner,
        ),
        deletedElsewhere: {
          BackupTombstone.keyFor(BackupCollection.meals, backup.meals.first.id),
        },
      );
      expect(_summary(offer: offer).drive.counts.meals, 2);
    });

    test('a backup made from another account is not past data of this one', () {
      final other = sampleSnapshot(meals: [sampleMeal('1', owner: 'someone-else')]);
      final summary = _summary(offer: _offerFor(other, const AccountRecords()));
      expect(summary.drive.check, DriveCheck.otherAccount);
      expect(summary.drive.toBringIn, 0);
      expect(summary.hasPastData, isFalse);
      expect(summary.drive.wasChecked, isTrue);
    });

    test('a backup holding only a profile or empty water days is no past data', () {
      final thin = sampleSnapshot(
        profile: sampleProfile(),
        hydration: [sampleWater('2026-12-20', 0)],
      );
      final summary = _summary(offer: _offerFor(thin, const AccountRecords()));
      expect(summary.drive.check, DriveCheck.none);
      expect(summary.hasPastData, isFalse);
    });

    test('every way the look can end is told apart', () {
      DriveCheck check(RestoreOffer offer) => _summary(offer: offer).drive.check;
      expect(check(const RestoreOffer(RestoreOfferKind.noBackup)), DriveCheck.none);
      expect(check(const RestoreOffer(RestoreOfferKind.needsReconnect)), DriveCheck.notConnected);
      expect(check(const RestoreOffer(RestoreOfferKind.unreadable)), DriveCheck.unreadable);
      expect(check(const RestoreOffer(RestoreOfferKind.unavailable)), DriveCheck.unavailable);
      final failed = _summary(
        offer: const RestoreOffer(RestoreOfferKind.failed, failure: DriveFailure.offline),
      );
      expect(failed.drive.check, DriveCheck.failed);
      expect(failed.drive.failure, DriveFailure.offline);
      for (final notChecked in [DriveCheck.notConnected, DriveCheck.unreadable, DriveCheck.failed]) {
        expect(DrivePastData(notChecked).wasChecked, isFalse, reason: '$notChecked');
      }
    });
  });

  group('whether there is past data', () {
    const noBackup = RestoreOffer(RestoreOfferKind.noBackup);

    test('an empty account with no backup has none, and nothing to start fresh from', () {
      final summary = _summary(offer: noBackup);
      expect(summary.hasPastData, isFalse);
      expect(summary.canStartFresh, isFalse);
    });

    test('records in the account alone are past data', () {
      final summary = _summary(account: AccountRecords(meals: [sampleMeal('1')]), offer: noBackup);
      expect(summary.hasPastData, isTrue);
      expect(summary.canStartFresh, isTrue);
    });

    test('records in the backup alone are past data', () {
      final backup = sampleSnapshot(meals: [sampleMeal('1')]);
      final summary = _summary(offer: _offerFor(backup, const AccountRecords()));
      expect(summary.account.hasRecords, isFalse);
      expect(summary.hasPastData, isTrue);
      expect(summary.canStartFresh, isTrue);
    });

    test('an account with only a saved profile can still start fresh', () {
      final summary = _summary(account: AccountRecords(profile: sampleProfile()), offer: noBackup);
      expect(summary.hasPastData, isFalse);
      expect(summary.canStartFresh, isTrue);
    });
  });

  group('the planner', () {
    test('a day of water recorded as deleted is not restored while the account has none', () {
      final backup = sampleSnapshot(hydration: [sampleWater('2026-12-20', 750)]);
      final deleted = {BackupTombstone.hydrationKeyFor(sampleOwner, '2026-12-20')};
      final plan = RestorePlanner.plan(
        backup: backup,
        account: const AccountRecords(),
        ownerId: sampleOwner,
        deletedOnDevice: deleted,
      );
      expect(plan.hydration, isEmpty);
      // Water logged again for that day is compared by time as before.
      final newer = RestorePlanner.plan(
        backup: backup,
        account: AccountRecords(
          hydration: [sampleWater('2026-12-20', 250, updatedAt: '2026-12-19T00:00:00.000Z')],
        ),
        ownerId: sampleOwner,
        deletedOnDevice: deleted,
      );
      expect(newer.hydration.single.waterMl, 750);
    });
  });

  group('safety copy file names', () {
    test('carry the UTC time, sort by it, and are no latest or dated copy', () {
      final name = DriveBackupFile.beforeResetNameFor(DateTime.utc(2026, 12, 28, 9, 5, 7));
      expect(name, 'nutrition-backup-before-reset-20261228T090507Z.json');
      final file = DriveBackupFile(id: 'f', name: name);
      expect(file.isBeforeReset, isTrue);
      expect(file.isLatest, isFalse);
      expect(file.dateKey, isNull);
      final later = DriveBackupFile.beforeResetNameFor(DateTime.utc(2027, 1, 1));
      expect(later.compareTo(name), greaterThan(0));
      expect(
        const DriveBackupFile(id: 'f', name: 'nutrition-backup-2026-12-28.json').isBeforeReset,
        isFalse,
      );
    });
  });
}
