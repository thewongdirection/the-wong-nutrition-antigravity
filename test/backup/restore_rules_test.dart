// Whose backup may be restored, and what the check after sign-in takes to
// have been deleted. Sample data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_data_source.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/restore_planner.dart';

import '../acceptance/support.dart';

RestorePlan _plan(
  BackupSnapshot backup, {
  AccountRecords account = const AccountRecords(),
  String ownerId = sampleOwner,
  bool absentMeansDeleted = false,
}) =>
    RestorePlanner.plan(
      backup: backup,
      account: account,
      ownerId: ownerId,
      absentMeansDeleted: absentMeansDeleted,
    );

void main() {
  group('RestorePlanner.belongsTo', () {
    test('the profile names the account', () {
      final mine = sampleSnapshot(profile: sampleProfile());
      expect(RestorePlanner.belongsTo(mine, sampleOwner), isTrue);
      expect(RestorePlanner.belongsTo(mine, 'owner2'), isFalse);
    });

    test('a profile that names another account outweighs records that look like ours', () {
      final backup = sampleSnapshot(
        profile: UserProfile.defaults(ownerId: 'owner2'),
        meals: [sampleMeal('1')],
      );
      expect(RestorePlanner.belongsTo(backup, sampleOwner), isFalse);
      expect(_plan(backup).isEmpty, isTrue);
    });

    test('without a named account the records decide', () {
      final theirs = sampleSnapshot(
        meals: [sampleMeal('1', owner: 'owner2')],
        hydration: [sampleWater('2026-12-20', 900)],
      );
      expect(RestorePlanner.belongsTo(theirs, sampleOwner), isFalse);
      expect(_plan(theirs).isEmpty, isTrue, reason: 'their water is not restored either');

      final mixed = sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('1', owner: 'owner2')]);
      expect(RestorePlanner.belongsTo(mixed, sampleOwner), isTrue);
      expect([for (final m in _plan(mixed).meals) m.id], ['owner1_meal_1']);
    });

    test('a backup with no records that carry an id belongs to whoever reads it', () {
      final waterOnly = sampleSnapshot(hydration: [sampleWater('2026-12-20', 900)]);
      expect(RestorePlanner.belongsTo(waterOnly, sampleOwner), isTrue);
      expect(_plan(waterOnly).hydration, hasLength(1));
    });

    test('with cloud sync off the profile names nobody and the local ids decide', () {
      final local = sampleSnapshot(
        profile: UserProfile.defaults(),
        savedFoods: [sampleFood('1', owner: 'local')],
      );
      expect(RestorePlanner.belongsTo(local, 'local'), isTrue);
      expect(RestorePlanner.belongsTo(local, sampleOwner), isFalse);
    });
  });

  group('RestorePlanner, an account that is still in use', () {
    final backup = sampleSnapshot(
      profile: sampleProfile(updatedAt: '2026-12-23T00:00:00.000Z'),
      meals: [sampleMeal('1'), sampleMeal('2')],
      hydration: [
        sampleWater('2026-12-20', 900, updatedAt: '2026-12-23T00:00:00.000Z'),
        sampleWater('2026-12-21', 400),
      ],
      bodyMetrics: [sampleMetric('1'), sampleMetric('2')],
      savedFoods: [sampleFood('1'), sampleFood('2')],
    );
    final account = AccountRecords(
      profile: sampleProfile(updatedAt: '2026-12-01T00:00:00.000Z'),
      meals: [sampleMeal('1')],
      hydration: [sampleWater('2026-12-20', 500, updatedAt: '2026-12-20T00:00:00.000Z')],
      bodyMetrics: [sampleMetric('1')],
      savedFoods: [sampleFood('1')],
    );

    test('continuesFrom sees a shared meal, body metric or saved food', () {
      expect(RestorePlanner.continuesFrom(backup, account), isTrue);
      expect(RestorePlanner.continuesFrom(backup, const AccountRecords()), isFalse);
      expect(
        RestorePlanner.continuesFrom(backup, AccountRecords(meals: [sampleMeal('other')])),
        isFalse,
      );
      expect(
        RestorePlanner.continuesFrom(backup, AccountRecords(savedFoods: [sampleFood('2')])),
        isTrue,
      );
      // The same day of water on both sides shows nothing.
      expect(
        RestorePlanner.continuesFrom(
          backup,
          AccountRecords(hydration: [sampleWater('2026-12-20', 500)]),
        ),
        isFalse,
      );
    });

    test('by default everything the account lacks is planned', () {
      final plan = _plan(backup, account: account);
      expect([for (final m in plan.meals) m.id], ['owner1_meal_2']);
      expect([for (final m in plan.bodyMetrics) m.id], ['owner1_bm_2']);
      expect([for (final f in plan.savedFoods) f.id], ['owner1_food_2']);
      expect([for (final d in plan.hydration) d.dateKey], ['2026-12-20', '2026-12-21']);
      expect(plan.profile, isNotNull);
    });

    test('with absentMeansDeleted only newer copies of what it still holds are planned', () {
      final plan = _plan(backup, account: account, absentMeansDeleted: true);
      expect(plan.meals, isEmpty);
      expect(plan.bodyMetrics, isEmpty);
      expect(plan.savedFoods, isEmpty);
      expect([for (final d in plan.hydration) d.dateKey], ['2026-12-20']);
      expect(plan.profile, isNotNull);
    });
  });

  group('RestoreService, the check after sign-in', () {
    Device deviceWith(BackupSnapshot backup, FakeSource account) {
      final device = Device(source: account);
      device.drive.put(latestFile, BackupCodec.encode(backup));
      device.drive.restart();
      return device;
    }

    test('an account still in use is not offered what it lacks; Profile still lists it',
        () async {
      final device = deviceWith(
        sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('2')]),
        FakeSource(meals: [sampleMeal('1')]),
      );
      await device.restore.checkAfterSignIn();
      expect(device.restore.pendingOffer.value, isNull);

      final asked = await device.restore.findOffer();
      expect(asked.absentMeansDeleted, isFalse);
      expect(sortedIds(asked.plan!.meals), ['owner1_meal_2']);
    });

    test('an account that shares nothing with the backup is offered all of it', () async {
      final device = deviceWith(
        sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('2')]),
        FakeSource(meals: [sampleMeal('new')]),
      );
      await device.restore.checkAfterSignIn();
      final offer = device.restore.pendingOffer.value!;
      expect(offer.absentMeansDeleted, isFalse);
      expect(sortedIds(offer.plan!.meals), ['owner1_meal_1', 'owner1_meal_2']);

      // Restoring it goes on to the end, although after the first record
      // the account shares records with the backup.
      final outcome = await device.restore.restore(offer);
      expect(outcome.written, 2);
      expect(device.source.meals, hasLength(3));
    });

    test('an account still in use is offered a newer copy, and restoring writes only that',
        () async {
      final device = deviceWith(
        sampleSnapshot(
          meals: [sampleMeal('1'), sampleMeal('2')],
          hydration: [sampleWater('2026-12-20', 900, updatedAt: '2026-12-23T00:00:00.000Z')],
        ),
        FakeSource(
          meals: [sampleMeal('1')],
          hydration: [sampleWater('2026-12-20', 500, updatedAt: '2026-12-20T00:00:00.000Z')],
        ),
      );
      await device.restore.checkAfterSignIn();
      final offer = device.restore.pendingOffer.value!;
      expect(offer.absentMeansDeleted, isTrue);
      expect(offer.plan!.total, 1);
      await device.restore.restore(offer);
      expect(device.source.writes, ['water 2026-12-20']);
    });

    test('a deletion listed in a second copy of the latest backup counts', () async {
      final device = Device(source: FakeSource());
      device.drive
        ..put(
          latestFile,
          BackupCodec.encode(sampleSnapshot(
            meals: [sampleMeal('1'), sampleMeal('2')],
            createdAtUtc: '2026-12-24T07:00:00.000Z',
          )),
        )
        ..put(
          latestFile,
          BackupCodec.encode(sampleSnapshot(
            meals: [sampleMeal('1')],
            deleted: const [
              BackupTombstone(
                collection: BackupCollection.meals,
                id: 'owner1_meal_2',
                deletedAtUtc: '2026-12-24T05:00:00.000Z',
              ),
            ],
            createdAtUtc: '2026-12-24T06:00:00.000Z',
          )),
        );
      final offer = await device.restore.findOffer();
      expect(sortedIds(offer.plan!.meals), ['owner1_meal_1']);
      await device.restore.restore(offer);
      expect(sortedIds(device.source.meals), ['owner1_meal_1']);
    });
  });
}
