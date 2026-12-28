// The check for past data after a sign-in, the choice remembered for each
// account on the device, and "Restore past data".
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/backup/past_data_check.dart';
import 'package:the_wong_nutrition/services/backup/past_data_service.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import '../regression/support.dart' as app;
import 'past_data_support.dart';
import 'support.dart';

PastDataRig _rig({FakeAccount? account, String? token = 'token-1', MemorySettingsStore? storage}) {
  final rig = PastDataRig(account: account, token: token, storage: storage);
  addTearDown(rig.dispose);
  return rig;
}

void main() {
  group('the check after a sign-in', () {
    test('an account with no past data anywhere is not asked', () async {
      final rig = _rig(account: FakeAccount(profile: sampleProfile()));
      expect(await rig.pastData.checkAfterSignIn(), PastDataSignInCheck.nothingFound);
      expect(rig.pastData.pending.value, isNull);
      expect(rig.drive.folderId, isNull, reason: 'looking creates nothing in Drive');
    });

    test('records in the account are found, with what Drive holds beside them', () async {
      final rig = _rig();
      rig.putLatest(sampleSnapshot(meals: [sampleMeal('2'), sampleMeal('7')]));
      expect(await rig.pastData.checkAfterSignIn(), PastDataSignInCheck.asked);
      final summary = rig.pastData.pending.value!;
      expect(summary.ownerId, sampleOwner);
      expect(summary.account.meals, 2);
      expect(summary.account.alerts, 1);
      expect(summary.drive.check, DriveCheck.found);
      expect(summary.drive.counts.meals, 2);
      expect(summary.drive.toBringIn, 1);
    });

    test('an empty account whose Drive backup has records is asked too', () async {
      final rig = _rig(account: FakeAccount());
      rig.putLatest(sampleSnapshot(meals: [sampleMeal('1')]));
      expect(await rig.pastData.checkAfterSignIn(), PastDataSignInCheck.asked);
      expect(rig.pastData.pending.value!.account.hasRecords, isFalse);
    });

    test('with no Drive token the account is still checked, and Drive is marked not checked',
        () async {
      final rig = _rig(token: null);
      expect(await rig.pastData.checkAfterSignIn(), PastDataSignInCheck.asked);
      expect(rig.pastData.pending.value!.drive.check, DriveCheck.notConnected);
      expect(rig.drive.calls, isEmpty);
    });

    test('the look changes nothing in the account, in Drive or on the device', () async {
      final rig = _rig();
      rig.putLatest(sampleSnapshot(meals: [sampleMeal('7')]));
      final files = Map.of(rig.drive.files);
      await rig.pastData.checkAfterSignIn();
      expect(rig.account.writes, isEmpty);
      expect(rig.account.erased, isEmpty);
      expect(rig.drive.files, files);
      expect(rig.storage.values, isEmpty);
    });

    test('nobody signed in, or a switch during the look: nothing is shown', () async {
      final signedOut = _rig()..signInAs(null);
      expect(await signedOut.pastData.checkAfterSignIn(), PastDataSignInCheck.stopped);

      final rig = _rig();
      rig.putLatest(sampleSnapshot(meals: [sampleMeal('7')]));
      rig.drive.gate = Completer<void>();
      final check = rig.pastData.checkAfterSignIn();
      await pumpEventQueue();
      rig.signInAs('owner2', token: 'token-b');
      rig.drive.gate!.complete();
      expect(await check, PastDataSignInCheck.stopped);
      expect(rig.pastData.pending.value, isNull);
    });

    test('a pending question is dropped when the account changes', () async {
      final rig = _rig();
      await rig.pastData.checkAfterSignIn();
      expect(rig.pastData.pending.value, isNotNull);
      rig.signInAs(null);
      expect(rig.pastData.pending.value, isNull);
    });
  });

  group('the choice remembered on the device', () {
    test('"Not now" records nothing: the next sign-in asks again', () async {
      final rig = _rig();
      await rig.pastData.checkAfterSignIn();
      rig.pastData.clearPending();
      expect(await rig.pastData.checkAfterSignIn(), PastDataSignInCheck.asked);
      expect(rig.pastData.pending.value, isNotNull);
    });

    test('after "Restore past data" the account is not asked again', () async {
      final rig = _rig();
      rig.putLatest(sampleSnapshot(meals: [sampleMeal('7')]));
      await rig.pastData.checkAfterSignIn();
      final summary = rig.pastData.pending.value!;
      rig.pastData.clearPending();
      await rig.pastData.restorePastData(summary);
      expect(await rig.settings.pastDataChoice(sampleOwner), 'restored');
      expect(await rig.pastData.checkAfterSignIn(), PastDataSignInCheck.alreadyChosen);
      expect(rig.pastData.pending.value, isNull);
    });

    test('after "Start fresh" the account is not asked again', () async {
      final rig = _rig();
      await rig.reset.startFresh();
      expect(await rig.pastData.checkAfterSignIn(), PastDataSignInCheck.alreadyChosen);
    });

    test('it is kept per account, and survives a restart of the app', () async {
      final storage = MemorySettingsStore();
      final rig = _rig(storage: storage);
      await rig.pastData.recordChoice(sampleOwner, PastDataChoice.restored);

      final restarted = _rig(storage: storage);
      expect(await restarted.pastData.checkAfterSignIn(), PastDataSignInCheck.alreadyChosen);

      final other = _rig(account: fullAccount(owner: 'owner2'), storage: storage);
      expect(await other.pastData.checkAfterSignIn(), PastDataSignInCheck.asked);
      await other.pastData.recordChoice('owner2', PastDataChoice.startedFresh);
      final settings = DeviceSettings(storage);
      expect(await settings.pastDataChoice(sampleOwner), 'restored');
      expect(await settings.pastDataChoice('owner2'), 'startedFresh');
      expect(await settings.pastDataChoice('owner3'), '');
    });

    test('a choice is never recorded for an account that is not signed in', () async {
      final rig = _rig();
      await rig.pastData.recordChoice('owner2', PastDataChoice.restored);
      expect(await rig.settings.pastDataChoice('owner2'), '');
    });

    test('once chosen, the later check still offers what a Drive backup has besides',
        () async {
      final rig = _rig(account: FakeAccount());
      await rig.pastData.recordChoice(sampleOwner, PastDataChoice.restored);
      rig.putLatest(sampleSnapshot(meals: [sampleMeal('7')]));
      expect(await rig.pastData.checkAfterSignIn(), PastDataSignInCheck.alreadyChosen);
      await rig.restore.checkAfterSignIn();
      expect(rig.restore.pendingOffer.value?.kind, RestoreOfferKind.available);
    });
  });

  group('Restore past data', () {
    test('keeps what the account holds and brings in what it lacks', () async {
      final rig = _rig();
      rig.putLatest(sampleSnapshot(
        meals: [sampleMeal('2', calories: 999), sampleMeal('7')],
        hydration: [sampleWater('2026-12-10', 400)],
      ));
      final summary = (await rig.pastData.look())!;
      final progress = <(int, int)>[];
      final outcome = await rig.pastData.restorePastData(
        summary,
        onProgress: (written, total) => progress.add((written, total)),
      );
      expect(outcome.end, RestoreEnd.completed);
      expect(rig.account.writes, ['water 2026-12-10', 'meal owner1_meal_7']);
      expect(progress, [(1, 2), (2, 2)]);
      expect(rig.account.meals.map((m) => m.id),
          unorderedEquals(['owner1_meal_1', 'owner1_meal_2', 'owner1_meal_7']));
      expect(rig.account.meals.firstWhere((m) => m.id == 'owner1_meal_2').calories, 500,
          reason: 'the account\'s own copy stays');
      expect(rig.account.erased, isEmpty);
    });

    test('it uses the full plan even when the account already holds records from the backup',
        () async {
      // The automatic check of the older flow would take the missing meal
      // for a deleted one; an explicit restore brings it in.
      final rig = _rig(account: FakeAccount(meals: [sampleMeal('1')]));
      rig.putLatest(sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('2')]));
      final summary = (await rig.pastData.look())!;
      expect(summary.drive.offer!.absentMeansDeleted, isFalse);
      await rig.pastData.restorePastData(summary);
      expect(rig.account.writes, ['meal owner1_meal_2']);
    });

    test('recorded deletions and another account\'s backup are never brought in', () async {
      final rig = _rig(account: FakeAccount(meals: [sampleMeal('1')]));
      await rig.tombstones.add(sampleOwner, 'mealEntries', 'owner1_meal_2');
      rig.putLatest(sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('2')]));
      var summary = (await rig.pastData.look())!;
      expect(summary.drive.toBringIn, 0);
      await rig.pastData.restorePastData(summary);
      expect(rig.account.writes, isEmpty);

      final other = _rig(account: FakeAccount(meals: [sampleMeal('1')]));
      other.putLatest(sampleSnapshot(meals: [sampleMeal('5', owner: 'someone-else')]));
      summary = (await other.pastData.look())!;
      expect(summary.drive.check, DriveCheck.otherAccount);
      await other.pastData.restorePastData(summary);
      expect(other.account.writes, isEmpty);
    });

    test('with nothing to bring in it only confirms, and records the choice', () async {
      final rig = _rig();
      final summary = (await rig.pastData.look())!;
      final outcome = await rig.pastData.restorePastData(summary);
      expect((outcome.end, outcome.written, outcome.total), (RestoreEnd.completed, 0, 0));
      expect(rig.account.writes, isEmpty);
      expect(await rig.settings.pastDataChoice(sampleOwner), 'restored');
    });

    test('a restore that fails records no choice, and a second run finishes it', () async {
      final rig = _rig(account: FakeAccount());
      rig.putLatest(sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('2'), sampleMeal('3')]));
      final summary = (await rig.pastData.look())!;
      rig.account.failOnWrite = 2;
      final first = await rig.pastData.restorePastData(summary);
      expect((first.end, first.written), (RestoreEnd.failed, 1));
      expect(await rig.settings.pastDataChoice(sampleOwner), '');
      final second = await rig.pastData.restorePastData((await rig.pastData.look())!);
      expect(second.end, RestoreEnd.completed);
      expect(rig.account.meals, hasLength(3));
      expect(await rig.settings.pastDataChoice(sampleOwner), 'restored');
    });

    test('a summary found for one account is never restored into another', () async {
      final rig = _rig(account: FakeAccount());
      rig.putLatest(sampleSnapshot(meals: [sampleMeal('1')]));
      final summary = (await rig.pastData.look())!;
      rig.signInAs('owner2', token: 'token-b');
      final outcome = await rig.pastData.restorePastData(summary);
      expect(outcome.end, RestoreEnd.cancelled);
      expect(rig.account.writes, isEmpty);
      expect(await rig.settings.pastDataChoice('owner2'), '');
    });
  });

  group('in the app\'s store', () {
    NutritionStore store({FakeDrive? drive, MemorySettingsStore? storage}) {
      final store = NutritionStore(
        enableFirebase: false,
        driveAuth: FakeDriveAuth(token: 'token-1'),
        driveClient: drive ?? FakeDrive(),
        settingsStore: storage ?? MemorySettingsStore(),
      );
      addTearDown(store.dispose);
      return store;
    }

    test('an empty account sees no sheet, no notice and no restore offer', () async {
      final s = store();
      await s.checkForPastData();
      expect(s.pastData.pending.value, isNull);
      expect(s.signInNotice.value, isNull);
      expect(s.restore.pendingOffer.value, isNull);
    });

    test('past data opens the one sheet in place of the notice and the restore offer',
        () async {
      final s = store();
      await s.logFood(food: app.sampleFood(), mealType: app.sampleEntry().mealType);
      await s.checkForPastData();
      expect(s.pastData.pending.value!.account.meals, 1);
      expect(s.signInNotice.value, isNull);
      expect(s.restore.pendingOffer.value, isNull);
    });

    test('once a choice is made, the notice and the later restore check run as before',
        () async {
      final s = store();
      await s.logFood(food: app.sampleFood(), mealType: app.sampleEntry().mealType);
      await s.pastData.restorePastData((await s.pastData.look())!);
      await s.checkForPastData();
      expect(s.pastData.pending.value, isNull);
      expect(s.signInNotice.value, startsWith('Loaded 1 meal'));
    });

    test('Start fresh empties the store through its own removal paths', () async {
      final s = store();
      await s.logFood(
        food: app.sampleFood(),
        mealType: app.sampleEntry().mealType,
        cacheFoodInLibrary: true,
      );
      await s.addWater(500);
      await s.saveCustomFood(app.sampleFood(id: 'second', name: 'Second'));
      await s.saveProfile(s.profile.copyWith(dailyCalorieGoal: 1234));
      final outcome = await s.accountReset.startFresh();
      expect(outcome.end.name, 'completed');
      expect(s.allMeals, isEmpty);
      expect(s.selectedDayWaterMl, 0);
      expect(s.savedFoods, isEmpty);
      expect(s.alerts, isEmpty);
      expect(s.backupRecords.hydration, isEmpty);
      expect(s.profile.dailyCalorieGoal, isNot(1234));
      final summary = (await s.pastData.look())!;
      expect(summary.hasPastData, isFalse);
    });
  });
}
