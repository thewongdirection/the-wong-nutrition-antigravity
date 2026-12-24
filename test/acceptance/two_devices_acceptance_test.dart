// Requirements B and C with two phones signed in to the same account and
// sharing one Google Drive. Sample data only.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import 'support.dart';

/// Restores whatever [store] is offered from its Drive.
Future<RestoreOffer> _restoreInto(NutritionStore store) async {
  final offer = await store.restore.findOffer();
  if (offer.kind == RestoreOfferKind.available) {
    final outcome = await store.restore.restore(offer);
    expect(outcome.end, RestoreEnd.completed);
  }
  return offer;
}

List<String> _mealNames(NutritionStore store) =>
    [for (final meal in store.allMeals) meal.foodName]..sort();

void main() {
  group('two phones, the app\'s own store', () {
    late FakeDrive drive;
    late NutritionStore phoneA;
    late NutritionStore phoneB;

    setUp(() async {
      drive = FakeDrive();
      phoneA = appStore(drive: drive, settings: MemorySettingsStore());
      phoneB = appStore(drive: drive, settings: MemorySettingsStore());
      await phoneA.loadDeviceSettings();
      await phoneB.loadDeviceSettings();
      await phoneA.backup.setEnabled(true);
      await phoneB.backup.setEnabled(true);
    });

    test('a new phone gets everything the first phone recorded, exactly once', () async {
      await phoneA.saveProfile(UserProfile.defaults().copyWith(dailyCalorieGoal: 1900));
      await phoneA.logFood(food: bowl(name: 'Breakfast Bowl'), mealType: MealType.breakfast);
      await phoneA.logFood(food: bowl(name: 'Lunch Bowl'), mealType: MealType.lunch);
      await phoneA.addWater(250);
      await phoneA.addWater(250);
      await phoneA.saveBodyMetric(BodyMetric(
        id: '',
        ownerId: '',
        dateKey: phoneA.selectedDateKey,
        weightKg: 70,
        source: 'manual',
        recordedAt: DateTime.now().toUtc().toIso8601String(),
      ));
      expect(await phoneA.backup.backUpNow(), isTrue);

      final offer = await _restoreInto(phoneB);
      expect(offer.kind, RestoreOfferKind.available);
      expect(_mealNames(phoneB), ['Breakfast Bowl', 'Lunch Bowl']);
      expect([for (final m in phoneB.allMeals) m.id]..sort(),
          [for (final m in phoneA.allMeals) m.id]..sort());
      expect(phoneB.selectedDayWaterMl, 500);
      expect(phoneB.bodyMetrics.single.weightKg, 70);
      expect(phoneB.bodyMetrics.single.id, phoneA.bodyMetrics.single.id);
      // Saving a body measurement may re-derive the goals on the first
      // phone; whatever it holds is what the second phone must get.
      expect(phoneB.profile.dailyCalorieGoal, phoneA.profile.dailyCalorieGoal);
      expect(phoneB.profile.dailyProteinGoal, phoneA.profile.dailyProteinGoal);

      // Restoring again, and again after the second phone backs up, adds nothing.
      expect((await _restoreInto(phoneB)).kind, RestoreOfferKind.upToDate);
      expect(await phoneB.backup.backUpNow(), isTrue);
      // With cloud sync off each phone is its own account, and the profile
      // the second phone restored carries the time of that restore; the
      // records themselves must not be offered again.
      final back = await phoneA.restore.findOffer();
      expect(back.plan?.meals ?? const <MealEntry>[], isEmpty);
      expect(back.plan?.hydration ?? const [], isEmpty);
      expect(back.plan?.bodyMetrics ?? const <BodyMetric>[], isEmpty);
      expect(back.plan?.savedFoods ?? const <FoodItem>[], isEmpty);
      expect(phoneA.allMeals, hasLength(2));
      expect(phoneB.allMeals, hasLength(2));
    });

    test('a saved food made on one phone reaches the other', () async {
      await phoneA.saveCustomFood(bowl(name: 'Home Granola'));
      expect(await phoneA.backup.backUpNow(), isTrue);
      await _restoreInto(phoneB);
      // BUG: lib/services/nutrition_store.dart:966 keeps a saved food under
      // the id it arrived with when cloud sync is off (`_savedFoods =
      // [item, ...]`), not under the `local_food_...` id worked out six
      // lines above, and lib/services/backup/restore_planner.dart:69-71 only
      // restores ids that start with the account id. Expected: every saved
      // food in a backup can be restored. Actual: with cloud sync off (the
      // browser test build) saved foods are backed up but never restored.
      // With cloud sync on the id is the document id, so this does not
      // arise there.
      expect([for (final f in phoneB.savedFoods) f.name], ['Home Granola']);
    });

    test('both phones edit the same day: meals from both, no copies, newer water wins',
        () async {
      await phoneA.logFood(food: bowl(name: 'From Phone A'), mealType: MealType.lunch);
      await phoneA.addWater(250);
      await phoneA.addWater(250); // 500 ml, the earlier figure
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await phoneB.logFood(food: bowl(name: 'From Phone B'), mealType: MealType.dinner);
      await phoneB.addWater(250);
      await phoneB.addWater(250);
      await phoneB.addWater(250); // 750 ml, the later figure

      expect(await phoneA.backup.backUpNow(), isTrue);
      await _restoreInto(phoneB);
      expect(_mealNames(phoneB), ['From Phone A', 'From Phone B']);
      expect(phoneB.selectedDayWaterMl, 750, reason: 'the older figure must not replace it');

      expect(await phoneB.backup.backUpNow(), isTrue);
      await _restoreInto(phoneA);
      expect(_mealNames(phoneA), ['From Phone A', 'From Phone B']);
      expect(phoneA.selectedDayWaterMl, 750, reason: 'the newer figure arrives');

      // Round and round: nothing drifts, nothing is added.
      for (var i = 0; i < 3; i++) {
        expect(await phoneA.backup.backUpNow(), isTrue);
        await _restoreInto(phoneB);
        expect(await phoneB.backup.backUpNow(), isTrue);
        await _restoreInto(phoneA);
      }
      expect(phoneA.allMeals, hasLength(2));
      expect(phoneB.allMeals, hasLength(2));
      expect(phoneA.selectedDayWaterMl, 750);
      expect(phoneB.selectedDayWaterMl, 750);
    });

    test('deleted on one phone, restored on the other: it does not come back to the first',
        () async {
      await phoneA.logFood(food: bowl(name: 'Keep'), mealType: MealType.lunch);
      await phoneA.logFood(food: bowl(name: 'Delete Me'), mealType: MealType.lunch);
      expect(await phoneA.backup.backUpNow(), isTrue);
      await _restoreInto(phoneB);
      expect(phoneB.allMeals, hasLength(2));

      await phoneA.deleteMeal(phoneA.allMeals.firstWhere((m) => m.foodName == 'Delete Me'));
      await settle();
      expect(await phoneA.backup.backUpNow(), isTrue);

      // The second phone still holds the meal (its own copy) and backs up.
      expect((await _restoreInto(phoneB)).kind, RestoreOfferKind.upToDate);
      await phoneB.logFood(food: bowl(name: 'Later Snack'), mealType: MealType.snack);
      expect(await phoneB.backup.backUpNow(), isTrue);

      // The first phone restores from that: the snack arrives, the deleted
      // meal does not.
      await _restoreInto(phoneA);
      expect(_mealNames(phoneA), ['Keep', 'Later Snack']);
    });
  });

  group('two phones, one account, at the service level', () {
    Device phone(HookedDrive drive, FakeSource account, {DateTime? now}) =>
        Device(drive: drive, source: account, now: now);

    test('deleted on one phone while its backup cannot run, then the other phone looks '
        'for a restore: the deleted meal is not offered back', () async {
      // One account: both phones see the same records.
      final drive = HookedDrive();
      final account = FakeSource(meals: [sampleMeal('1'), sampleMeal('2')]);
      final phoneA = phone(drive, account);
      final phoneB = phone(drive, account);
      await phoneA.backup.setEnabled(true);
      expect(await phoneA.backup.backUpNow(), isTrue);

      // An hour later phone A's Drive token has lapsed (it always does
      // after 55 minutes, and after every restart). The person deletes a meal.
      phoneA.advance(const Duration(hours: 1));
      await phoneA.deleteMeal('owner1_meal_2');
      expect(await phoneA.backup.backUpNow(), isFalse);
      expect(sortedIds(account.meals), ['owner1_meal_1']);

      // They sign in on phone B, which checks Drive.
      await phoneB.restore.checkAfterSignIn();
      final offer = phoneB.restore.pendingOffer.value;
      // BUG: lib/services/backup/tombstone_log.dart:4-6 with
      // lib/services/backup/restore_service.dart:203-211. A deletion is
      // remembered only on the phone that made it until that phone's next
      // successful backup. Expected: a record deleted from the account is
      // never offered back. Actual: another phone (or this phone after its
      // app data is cleared) sees a backup that still holds the meal, sees
      // the account without it, and offers to restore it.
      expect(sortedIds(offer?.plan?.meals ?? const <MealEntry>[]), isEmpty);
    });

    test('the other phone\'s later backup keeps the deletion the first phone recorded',
        () async {
      final drive = HookedDrive();
      final account = FakeSource(meals: [sampleMeal('1'), sampleMeal('2')]);
      final phoneA = phone(drive, account);
      final phoneB = phone(drive, account);
      await phoneA.backup.setEnabled(true);
      await phoneB.backup.setEnabled(true);
      expect(await phoneB.backup.backUpNow(), isTrue);

      await phoneA.deleteMeal('owner1_meal_2');
      expect(await phoneA.backup.backUpNow(), isTrue);
      expect([for (final t in phoneA.latest().deleted) t.id], ['owner1_meal_2']);

      account.meals.add(sampleMeal('3'));
      expect(await phoneB.backup.backUpNow(), isTrue);
      // BUG: lib/services/backup/backup_service.dart:54 and :231-232. The
      // deletions already in Drive are "read once per account" and kept in
      // memory (`_carried`), so a phone that backed up before another phone
      // recorded a deletion writes its stale list over the newer one.
      // Expected: every backup carries forward the deletions in the backup
      // it replaces. Actual: the other phone's deletion disappears from the
      // latest backup.
      expect([for (final t in phoneB.latest().deleted) t.id], ['owner1_meal_2']);
    });

    test('a previous backup that vanishes while it is being read does not lose its '
        'deletions', () async {
      final drive = HookedDrive();
      final account = FakeSource(meals: [sampleMeal('1'), sampleMeal('2')]);
      final first = phone(drive, account);
      await first.backup.setEnabled(true);
      await first.deleteMeal('owner1_meal_2');
      expect(await first.backup.backUpNow(), isTrue);

      // The app restarts; the next run's download is answered "not found"
      // once (Drive does this now and then for a file being replaced).
      final restarted = phone(drive, account, now: DateTime(2026, 12, 25, 9));
      await restarted.backup.setEnabled(true);
      drive.restart();
      drive.failNext['download'] = DriveFailure.notFound;
      await restarted.backup.backUpNow();
      // BUG: lib/services/backup/backup_service.dart:235 (`if
      // (downloaded.failure == DriveFailure.notFound) return const
      // DriveResult.ok([])`). Expected: the deletions in Drive are carried
      // into the next backup, or that run stops. Actual: a single 404 on
      // the download makes the run carry no deletions and overwrite the
      // latest backup with an empty deleted list.
      expect([for (final t in restarted.latest().deleted) t.id], ['owner1_meal_2']);
    });

    test('a damaged latest backup does not make the next backup forget the deletions',
        () async {
      final drive = HookedDrive();
      final account = FakeSource(meals: [sampleMeal('1'), sampleMeal('2')]);
      final first = phone(drive, account, now: DateTime(2026, 12, 23, 9));
      await first.backup.setEnabled(true);
      await first.deleteMeal('owner1_meal_2');
      expect(await first.backup.backUpNow(), isTrue);
      final id = drive.idOf(latestFile)!;
      drive.files[id] = (name: latestFile, content: '{"damaged":');

      final restarted = phone(drive, account, now: DateTime(2026, 12, 24, 9));
      await restarted.backup.setEnabled(true);
      expect(await restarted.backup.backUpNow(), isTrue);
      // BUG: lib/services/backup/backup_service.dart:237-238. "A previous
      // backup that cannot be read carries nothing", although yesterday's
      // dated copy in the same folder is readable and lists the deletion.
      // Expected: deletions survive a damaged latest file. Actual: the new
      // backup's deleted list is empty.
      expect([for (final t in restarted.latest().deleted) t.id], ['owner1_meal_2']);
    });

    test('both phones make the first backup at the same moment: one latest file and one '
        'dated copy', () async {
      final drive = HookedDrive();
      // Before the cloud has synced, each phone holds its own new meal.
      final phoneA = phone(drive, FakeSource(meals: [sampleMeal('a')]));
      final phoneB = phone(drive, FakeSource(meals: [sampleMeal('b')]));
      await phoneA.backup.setEnabled(true);
      await phoneB.backup.setEnabled(true);

      drive.gate = Completer<void>();
      final runA = phoneA.backup.backUpNow();
      final runB = phoneB.backup.backUpNow();
      await settle(5);
      // Let the calls through one step at a time so the two runs interleave.
      for (var step = 0; step < 12; step++) {
        final gate = drive.gate!;
        drive.gate = Completer<void>();
        gate.complete();
        await settle(5);
      }
      drive.gate!.complete();
      drive.gate = null;
      expect(await runA, isTrue);
      expect(await runB, isTrue);

      // BUG: lib/services/backup/backup_service.dart:166-209. Each run
      // decides "create" or "replace" from a listing made before it
      // uploads, and nothing notices that another phone created the same
      // file in between. Expected: one `nutrition-backup.json` and one copy
      // for the day. Actual: two files with each name stay in the folder
      // for good (retention never removes a same-day duplicate), and which
      // one a later backup updates or a restore reads depends on the order
      // Drive lists them in.
      expect(drive.names.where((n) => n == latestFile), hasLength(1));
      expect(drive.names.where((n) => n == 'nutrition-backup-2026-12-24.json'), hasLength(1));
    });

    test('after both made a first backup, every later backup and restore still agree',
        () async {
      // Whatever the first moment left behind, the phones must converge.
      final drive = HookedDrive();
      final account = FakeSource(meals: [sampleMeal('a'), sampleMeal('b')]);
      final phoneA = phone(drive, account);
      final phoneB = phone(drive, account);
      await phoneA.backup.setEnabled(true);
      await phoneB.backup.setEnabled(true);
      await Future.wait([phoneA.backup.backUpNow(), phoneB.backup.backUpNow()]);

      account.meals.add(sampleMeal('c'));
      expect(await phoneA.backup.backUpNow(), isTrue);
      account.meals.add(sampleMeal('d'));
      expect(await phoneB.backup.backUpNow(), isTrue);

      final fresh = Device(drive: drive, source: FakeSource());
      final offer = await fresh.restore.findOffer();
      expect(offer.kind, RestoreOfferKind.available);
      await fresh.restore.restore(offer);
      expect(sortedIds(fresh.source.meals),
          ['owner1_meal_a', 'owner1_meal_b', 'owner1_meal_c', 'owner1_meal_d']);
    });

    test('one phone backs up while the other restores: nothing is written twice or lost',
        () async {
      final drive = HookedDrive();
      final phoneA = phone(drive, FakeSource(meals: manyMeals(300)));
      await phoneA.backup.setEnabled(true);
      expect(await phoneA.backup.backUpNow(), isTrue);

      final phoneB = phone(drive, FakeSource());
      final offer = await phoneB.restore.findOffer();
      phoneA.source.meals.add(sampleMeal('extra'));
      final results = await Future.wait<Object>([
        phoneB.restore.restore(offer),
        phoneA.backup.backUpNow(),
      ]);
      expect((results[0] as RestoreOutcome).end, RestoreEnd.completed);
      expect(results[1], isTrue);
      expect(phoneB.source.meals, hasLength(300));
      expect(phoneB.source.writes.toSet(), hasLength(300));
      expect(BackupCodec.decode(drive.contentOf(latestFile)!).snapshot!.meals, hasLength(301));

      // The next look finds the one new meal.
      final next = await phoneB.restore.findOffer();
      expect(sortedIds(next.plan!.meals), ['owner1_meal_extra']);
    });

    test('a restore on one phone does not undo a deletion made on it meanwhile', () async {
      final drive = HookedDrive();
      final account = FakeSource(meals: [sampleMeal('1')]);
      final other = phone(drive, FakeSource(meals: [sampleMeal('1'), sampleMeal('2'), sampleMeal('3')]));
      await other.backup.setEnabled(true);
      await other.backup.backUpNow();

      final device = phone(drive, account);
      final offer = await device.restore.findOffer();
      expect(sortedIds(offer.plan!.meals), ['owner1_meal_2', 'owner1_meal_3']);
      // Before tapping Restore the person deletes meal 3 on the other
      // phone; the deletion reaches this account and this phone notes it.
      await device.backup.noteDeleted(BackupCollection.meals, 'owner1_meal_3');
      await device.restore.restore(offer);
      expect(sortedIds(device.source.meals), ['owner1_meal_1', 'owner1_meal_2']);
    });
  });
}
