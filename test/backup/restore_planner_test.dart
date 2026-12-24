import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/backup/backup_data_source.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/restore_planner.dart';

import 'support.dart';

RestorePlan _plan(
  BackupSnapshot backup, {
  AccountRecords account = const AccountRecords(),
  Set<String> deletedOnDevice = const {},
}) => RestorePlanner.plan(
  backup: backup,
  account: account,
  ownerId: sampleOwner,
  deletedOnDevice: deletedOnDevice,
);

void main() {
  test('records the account lacks are restored', () {
    final plan = _plan(
      sampleSnapshot(
        profile: sampleProfile(),
        meals: [sampleMeal('1'), sampleMeal('2')],
        hydration: [sampleWater('2026-12-20', 750)],
        bodyMetrics: [sampleMetric('1')],
        savedFoods: [sampleFood('1')],
      ),
    );
    expect(plan.meals, hasLength(2));
    expect(plan.hydration, hasLength(1));
    expect(plan.bodyMetrics, hasLength(1));
    expect(plan.savedFoods, hasLength(1));
    expect(plan.profile, isNotNull);
    expect(plan.total, 6);
    expect(plan.isEmpty, isFalse);
  });

  test('an account that has everything gets an empty plan', () {
    final backup = sampleSnapshot(
      profile: sampleProfile(),
      meals: [sampleMeal('1')],
      hydration: [sampleWater('2026-12-20', 750)],
      bodyMetrics: [sampleMetric('1')],
      savedFoods: [sampleFood('1')],
    );
    final plan = _plan(
      backup,
      account: AccountRecords(
        profile: backup.profile,
        meals: backup.meals,
        hydration: backup.hydration,
        bodyMetrics: backup.bodyMetrics,
        savedFoods: backup.savedFoods,
      ),
    );
    expect(plan.isEmpty, isTrue);
  });

  test('a meal both sides have is left alone, whatever the backup says', () {
    final plan = _plan(
      sampleSnapshot(meals: [sampleMeal('1', calories: 900, loggedAt: '2027-01-01T00:00:00Z')]),
      account: AccountRecords(meals: [sampleMeal('1', calories: 500)]),
    );
    expect(plan.meals, isEmpty);
  });

  group('body metric with the same id', () {
    RestorePlan plan(String backupTime, String accountTime) => _plan(
      sampleSnapshot(bodyMetrics: [sampleMetric('1', recordedAt: backupTime, weightKg: 71)]),
      account: AccountRecords(bodyMetrics: [sampleMetric('1', recordedAt: accountTime)]),
    );

    test('the backup wins only when it is strictly newer', () {
      expect(plan('2026-12-20T02:00:00Z', '2026-12-20T01:00:00Z').bodyMetrics, hasLength(1));
    });

    test('equal times keep the account\'s copy', () {
      expect(plan('2026-12-20T01:00:00Z', '2026-12-20T01:00:00Z').bodyMetrics, isEmpty);
    });

    test('a newer copy in the account is never overwritten', () {
      expect(plan('2026-12-20T01:00:00Z', '2026-12-20T02:00:00Z').bodyMetrics, isEmpty);
    });

    test('times are compared as instants, not as text', () {
      // 09:30+08:00 is 01:30 UTC: later than 01:00Z although "09" sorts after "01".
      expect(plan('2026-12-20T09:30:00+08:00', '2026-12-20T01:00:00Z').bodyMetrics, hasLength(1));
      // 08:30+08:00 is 00:30 UTC: earlier.
      expect(plan('2026-12-20T08:30:00+08:00', '2026-12-20T01:00:00Z').bodyMetrics, isEmpty);
    });

    test('a copy for a different day is not written over the account\'s', () {
      final result = _plan(
        sampleSnapshot(
          bodyMetrics: [
            sampleMetric('1', dateKey: '2026-12-21', recordedAt: '2026-12-21T00:00:00Z'),
          ],
        ),
        account: AccountRecords(bodyMetrics: [sampleMetric('1')]),
      );
      expect(result.bodyMetrics, isEmpty);
    });
  });

  group('water', () {
    test('a day the account lacks is restored unless it is zero', () {
      final plan = _plan(
        sampleSnapshot(
          hydration: [sampleWater('2026-12-20', 500), sampleWater('2026-12-21', 0)],
        ),
      );
      expect(plan.hydration.map((d) => d.dateKey), ['2026-12-20']);
    });

    test('a newer total in the backup replaces the account\'s', () {
      final plan = _plan(
        sampleSnapshot(
          hydration: [sampleWater('2026-12-20', 1500, updatedAt: '2026-12-20T09:00:00Z')],
        ),
        account: AccountRecords(
          hydration: [sampleWater('2026-12-20', 500, updatedAt: '2026-12-20T05:00:00Z')],
        ),
      );
      expect(plan.hydration.single.waterMl, 1500);
    });

    test('an older, equal or undated total is not restored', () {
      for (final backupTime in ['2026-12-20T04:00:00Z', '2026-12-20T05:00:00Z', '']) {
        final plan = _plan(
          sampleSnapshot(hydration: [sampleWater('2026-12-20', 1500, updatedAt: backupTime)]),
          account: AccountRecords(
            hydration: [sampleWater('2026-12-20', 500, updatedAt: '2026-12-20T05:00:00Z')],
          ),
        );
        expect(plan.hydration, isEmpty, reason: backupTime);
      }
    });

    test('an account total with no known time is kept', () {
      final plan = _plan(
        sampleSnapshot(hydration: [sampleWater('2026-12-20', 1500)]),
        account: AccountRecords(hydration: [sampleWater('2026-12-20', 500, updatedAt: '')]),
      );
      expect(plan.hydration, isEmpty);
    });
  });

  group('deleted records', () {
    const tombstone = BackupTombstone(
      collection: BackupCollection.meals,
      id: 'owner1_meal_1',
      deletedAtUtc: '2026-12-22T00:00:00Z',
    );

    test('anything in the backup\'s deleted list is not restored', () {
      final plan = _plan(
        sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('2')], deleted: const [tombstone]),
      );
      expect(plan.meals.map((m) => m.id), ['owner1_meal_2']);
    });

    test('anything deleted on this device since is not restored', () {
      final plan = _plan(
        sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('2')]),
        deletedOnDevice: {tombstone.key},
      );
      expect(plan.meals.map((m) => m.id), ['owner1_meal_2']);
    });

    test('a deletion applies to its own collection only', () {
      final plan = _plan(
        sampleSnapshot(savedFoods: [sampleFood('1')]),
        deletedOnDevice: {BackupTombstone.keyFor(BackupCollection.meals, 'owner1_food_1')},
      );
      expect(plan.savedFoods, hasLength(1));
    });
  });

  test('records that belong to another account are never restored', () {
    final plan = _plan(
      sampleSnapshot(
        meals: [sampleMeal('1', owner: 'someoneelse')],
        bodyMetrics: [sampleMetric('1', owner: 'someoneelse')],
        savedFoods: [sampleFood('1', owner: 'someoneelse')],
      ),
    );
    expect(plan.isEmpty, isTrue);
  });

  test('an id that only starts with the same letters is not this account\'s', () {
    final plan = _plan(sampleSnapshot(meals: [sampleMeal('1', owner: 'owner12')]));
    expect(plan.meals, isEmpty);
  });

  group('profile', () {
    test('is restored when the account has none saved', () {
      expect(_plan(sampleSnapshot(profile: sampleProfile())).profile, isNotNull);
    });

    test('is restored only when the backup\'s is newer', () {
      final older = sampleProfile(updatedAt: '2026-12-01T00:00:00Z');
      final newer = sampleProfile(updatedAt: '2026-12-02T00:00:00Z');
      expect(
        _plan(sampleSnapshot(profile: newer), account: AccountRecords(profile: older)).profile,
        isNotNull,
      );
      expect(
        _plan(sampleSnapshot(profile: older), account: AccountRecords(profile: newer)).profile,
        isNull,
      );
      expect(
        _plan(sampleSnapshot(profile: older), account: AccountRecords(profile: older)).profile,
        isNull,
      );
    });
  });

  test('the date range covers the dated records in the plan', () {
    final plan = _plan(
      sampleSnapshot(
        meals: [sampleMeal('1', dateKey: '2026-11-03'), sampleMeal('2', dateKey: '2026-12-10')],
        hydration: [sampleWater('2026-12-24', 250)],
        savedFoods: [sampleFood('1')],
      ),
    );
    expect(plan.dateRange, (first: '2026-11-03', last: '2026-12-24'));
    expect(_plan(sampleSnapshot(savedFoods: [sampleFood('1')])).dateRange, isNull);
  });
}
