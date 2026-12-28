// Acceptance tests for "Past data found": after a sign-in the app looks in
// the Google account and its Drive backup and offers to restore the past
// data or to delete it all and start fresh.
//
// Written from the requirement, not from the code. Sample data only: no
// real person, account, health figure or credential appears here.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/account_notice.dart';
import 'package:the_wong_nutrition/services/backup/account_reset_service.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_data_source.dart';
import 'package:the_wong_nutrition/services/backup/backup_service.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/past_data_check.dart';
import 'package:the_wong_nutrition/services/backup/past_data_service.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/past_data_sheet.dart';

import '../regression/support.dart' as app;
import 'past_data_support.dart';
import 'support.dart';

const _latest = DriveBackupFile.latestName;
const _oldDated = 'nutrition-backup-2026-12-25.json';

/// The sample account on a device whose Drive holds [sampleBackup] as the
/// latest backup and as a dated copy from three days before.
HookedRig _scenario({HookedDrive? drive, HookedSettingsStore? storage, HookedAccount? account}) {
  final device = HookedRig(drive: drive, storage: storage, account: account);
  final backup = BackupCodec.encode(sampleBackup());
  device.drive
    ..put(_latest, backup)
    ..put(_oldDated, backup);
  return device;
}

/// Everything the sample account and [sampleBackup] hold between them.
AccountRecords _everything() => union(sampleAccount().records, recordsOf(sampleBackup()));

int _recordsIn(BackupSnapshot backup) =>
    backup.meals.length +
    backup.hydration.where((day) => day.waterMl > 0).length +
    backup.bodyMetrics.length +
    backup.savedFoods.length;

const _driveFailures = [
  DriveFailure.unauthorized,
  DriveFailure.forbidden,
  DriveFailure.rateLimited,
  DriveFailure.server,
  DriveFailure.timeout,
  DriveFailure.offline,
  DriveFailure.invalidResponse,
];

void main() {
  group('nothing is deleted without a full safety copy', () {
    test('looking, and the check after sign-in, change nothing anywhere', () async {
      final device = _scenario();
      final before = device.state();
      await device.rig.pastData.look();
      await device.rig.pastData.checkAfterSignIn();
      expect(device.account.erased, isEmpty);
      expect(device.account.writes, isEmpty);
      expect(device.drive.files, before.files);
      expect(device.storage.values, before.settings);
      expect(
        device.drive.calls.where((c) => c.startsWith('upload') || c.startsWith('delete')),
        isEmpty,
      );
    });

    test('the safety copy holds, record for record, all the account and its backup held',
        () async {
      final device = _scenario();
      final outcome = await device.rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.safetyCopy, SafetyCopyState.saved);
      expect(device.safetyCopies, [outcome.safetyCopyName]);
      final copy = device.drive.contentOf(outcome.safetyCopyName!)!;
      expect(BackupCodec.decode(copy).snapshot, isNotNull, reason: 'a readable backup file');
      expect(heldByFile(copy), heldByRecords(_everything()));
    });

    test('it was saved before the first record was removed', () async {
      final device = _scenario();
      String? copyAtFirstRemoval;
      device.account.beforeErase = (n) {
        if (n == 1) copyAtFirstRemoval = device.safetyCopies.singleOrNull;
      };
      await device.rig.reset.startFresh();
      expect(copyAtFirstRemoval, isNotNull);
      expect(fileHoldsAll(device.drive.contentOf(copyAtFirstRemoval!)!, _everything()), isTrue);
    });

    test('whichever Drive request fails, and however: records go only once a full copy is saved',
        () async {
      final clean = _scenario();
      await clean.rig.reset.startFresh();
      final requests = clean.drive.calls.length;
      expect(requests, greaterThan(6));

      for (final failure in _driveFailures) {
        for (var i = 0; i < requests; i++) {
          final device = _scenario();
          final original = heldByRecords(device.account.records);
          final latestBefore = device.drive.contentOf(_latest);
          device.drive.failAt[i] = failure;
          final outcome = await device.rig.reset.startFresh();
          final why = '${failure.name} at request $i';

          if (device.account.erased.isNotEmpty) {
            expect(
              device.safetyCopies.any(
                (name) => fileHoldsAll(device.drive.contentOf(name)!, sampleAccount().records),
              ),
              isTrue,
              reason: '$why: records were removed with no full safety copy in Drive',
            );
          }
          if (outcome.end == ResetEnd.safetyCopyNeeded) {
            expect(device.account.erased, isEmpty, reason: why);
            expect(heldByRecords(device.account.records), original, reason: why);
            expect(device.account.alerts, hasLength(1), reason: why);
            expect(device.drive.contentOf(_latest), latestBefore, reason: why);
            expect(await device.rig.tombstones.known(sampleOwner), isEmpty, reason: why);
            expect(await device.rig.settings.pastDataChoice(sampleOwner), '', reason: why);
          }
        }
      }
    });

    test('a token refused while the copy is uploading (401) deletes nothing', () async {
      final device = _scenario();
      device.drive.failNext['upload'] = DriveFailure.unauthorized;
      final outcome = await device.rig.reset.startFresh();
      expect(outcome.end, ResetEnd.safetyCopyNeeded);
      expect(outcome.safetyCopyProblem, SafetyCopyProblem.notConnected);
      expect(device.account.erased, isEmpty);
      expect(device.safetyCopies, isEmpty);
      expect(heldByRecords(device.account.records), heldByRecords(sampleAccount().records));
    });

    test('records too many for one copy: nothing is deleted', () async {
      final device = HookedRig(
        account: HookedAccount(
          savedFoods: [
            for (var i = 0; i <= BackupCodec.maxRecordsPerList; i++) sampleFood('$i'),
          ],
        ),
      );
      final outcome = await device.rig.reset.startFresh();
      expect(outcome.end, ResetEnd.safetyCopyNeeded);
      expect(outcome.safetyCopyProblem, SafetyCopyProblem.tooLarge);
      expect(device.account.erased, isEmpty);
      expect(device.account.savedFoods, hasLength(BackupCodec.maxRecordsPerList + 1));
      expect(device.drive.files, isEmpty);
    });

    test('without a copy it goes ahead only when told to, and says no copy was saved', () async {
      final device = _scenario();
      device.drive.failAlways['upload'] = DriveFailure.server;
      expect((await device.rig.reset.startFresh()).end, ResetEnd.safetyCopyNeeded);
      expect(device.account.erased, isEmpty);
      final outcome = await device.rig.reset.startFresh(withoutSafetyCopy: true);
      expect(outcome.safetyCopy, SafetyCopyState.none);
      expect(outcome.safetyCopyName, isNull);
      expect(device.account.meals, isEmpty);
      expect(describeResetOutcome(outcome), contains('No safety copy was saved.'));
    });

    test('no safety copy or backup ever holds a token or the Gemini key', () async {
      final drive = FakeDrive();
      final store = appStore(drive: drive, secrets: MemorySecretStore(fakeGeminiKey));
      await store.loadDeviceSettings();
      await store.logFood(food: bowl(), mealType: MealType.lunch);
      await store.addWater(500);
      await store.backup.setEnabled(true);
      await store.backup.backUpNow();
      final outcome = await store.accountReset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(drive.names.where((n) => n.contains('before-reset')), hasLength(1));
      for (final file in drive.files.values) {
        expect(file.content, isNot(contains(fakeToken)), reason: file.name);
        expect(file.content, isNot(contains(fakeGeminiKey)), reason: file.name);
        expect(file.content.toLowerCase(), isNot(contains('token')), reason: file.name);
        expect(file.content.toLowerCase(), isNot(contains('apikey')), reason: file.name);
      }
    });
  });

  group('a sign-out or account switch part-way', () {
    /// Runs [run] once for every point at which the account can change:
    /// after each Drive request, each write to the device's settings and
    /// each change to the account. At that point it signs out (or switches
    /// to another account) and then checks nothing more is written.
    Future<void> atEveryPoint(
      String what,
      Future<void> Function(HookedRig device) run, {
      required String? switchTo,
    }) async {
      final clean = _scenario();
      var settingsWrites = 0;
      clean.storage.afterWrite = (_) => settingsWrites++;
      await run(clean);
      final points = {
        'Drive request': clean.drive.calls.length,
        'settings write': settingsWrites,
        'account change': clean.account.changes,
      };
      expect(points.values.every((n) => n > 0), isTrue, reason: '$what: $points');

      for (final point in points.entries) {
        for (var i = 0; i < point.value; i++) {
          final device = _scenario();
          RigState? atSwitch;
          void change() {
            device.rig.signInAs(switchTo, token: switchTo == null ? null : fakeTokenB);
            atSwitch = device.state();
          }

          var writes = 0;
          switch (point.key) {
            case 'Drive request':
              device.drive.afterCall = (index, _) => index == i ? change() : null;
            case 'settings write':
              device.storage.afterWrite = (_) => writes++ == i ? change() : null;
            default:
              device.account.afterChange = (index) => index == i ? change() : null;
          }
          await run(device);
          final why = '$what, ${switchTo == null ? 'sign-out' : 'switch'} after '
              '${point.key} $i';
          expect(atSwitch, isNotNull, reason: why);
          device.expectUntouchedSince(atSwitch!, reason: why);
          if (switchTo != null) {
            expect(await device.rig.settings.pastDataChoice(switchTo), '', reason: why);
            expect(await device.rig.tombstones.known(switchTo), isEmpty, reason: why);
            expect(device.drive.tokens.skip(atSwitch!.calls), isEmpty, reason: why);
          }
        }
      }
    }

    for (final switchTo in [null, otherOwner]) {
      final how = switchTo == null ? 'sign-out' : 'switch to another account';
      test('Start fresh: a $how at any point writes nothing more', () async {
        await atEveryPoint(
          'Start fresh',
          (device) => device.rig.reset.startFresh(),
          switchTo: switchTo,
        );
      });

      test('Restore past data: a $how at any point writes nothing more', () async {
        await atEveryPoint(
          'Restore',
          (device) async {
            final summary = await device.rig.pastData.look();
            if (summary != null) await device.rig.pastData.restorePastData(summary);
          },
          switchTo: switchTo,
        );
      });
    }

    test('a Start fresh stopped by a sign-out ends as cancelled with no choice recorded',
        () async {
      final device = _scenario();
      device.account.afterChange = (index) {
        if (index == 2) device.rig.signInAs(null);
      };
      final outcome = await device.rig.reset.startFresh();
      expect(outcome.end, ResetEnd.cancelled);
      expect(outcome.deleted, 3);
      expect(await device.rig.settings.pastDataChoice(sampleOwner), '');
      expect(describeResetOutcome(outcome), contains('stopped because the account signed out'));
    });

    // BUG: lib/services/backup/account_reset_service.dart:167 (startFresh)
    // and lib/widgets/past_data_sheet.dart:189 (_startFresh). Expected: a
    // confirmation shown for one account can only ever delete that
    // account. Actual: startFresh() took no account and deleted whichever
    // account was signed in when "Delete and start fresh" was pressed, so
    // a switch while the confirmation was open deleted the new account's
    // records. (Added with the fix: before it there was no way to say
    // which account a run is for.)
    test('a deletion confirmed for one account never runs on another', () async {
      final device = _scenario();
      final confirmedFor = (await device.rig.pastData.look())!.ownerId;
      device.rig.signInAs(otherOwner, token: fakeTokenB);
      final before = device.state();
      final outcome = await device.rig.reset.startFresh(forOwner: confirmedFor);
      expect(outcome.end, ResetEnd.cancelled);
      expect(outcome.deleted, 0);
      device.expectUntouchedSince(before, reason: 'confirmed for another account');
      expect(await device.rig.settings.pastDataChoice(otherOwner), '');

      // For the account it was confirmed for, it runs.
      device.rig.signInAs(confirmedFor, token: fakeToken);
      expect((await device.rig.reset.startFresh(forOwner: confirmedFor)).end, ResetEnd.completed);
    });
  });

  group('one account never sees or touches another\'s data', () {
    BackupSnapshot othersBackup() => sampleSnapshot(
          profile: profileOf(otherOwner),
          meals: [sampleMeal('b1', owner: otherOwner), sampleMeal('b2', owner: otherOwner)],
          savedFoods: [sampleFood('b1', owner: otherOwner)],
        );

    /// The device's account becomes [otherOwner]'s, with one meal.
    void becomeOther(HookedRig device) {
      device.rig.signInAs(otherOwner, token: fakeTokenB);
      device.account
        ..profile = profileOf(otherOwner)
        ..meals.clear()
        ..hydration.clear()
        ..bodyMetrics.clear()
        ..savedFoods.clear()
        ..alerts.clear()
        ..meals.add(sampleMeal('b1', owner: otherOwner, dateKey: '2026-06-06'));
    }

    test('the question found for one account is dropped when another signs in', () async {
      final device = _scenario();
      expect(await device.rig.pastData.checkAfterSignIn(), PastDataSignInCheck.asked);
      final first = device.rig.pastData.pending.value!;
      expect(first.ownerId, sampleOwner);
      becomeOther(device);
      expect(device.rig.pastData.pending.value, isNull);

      expect(await device.rig.pastData.checkAfterSignIn(), PastDataSignInCheck.asked);
      final second = device.rig.pastData.pending.value!;
      expect(second.ownerId, otherOwner);
      expect(second.account.meals, 1);
      expect(second.account.firstDay, '2026-06-06');
      expect(second.account.waterDays + second.account.bodyMetrics + second.account.savedFoods, 0);
      // The Drive still holds the first account's backup: it is not shown.
      expect(second.drive.check, DriveCheck.otherAccount);
      expect(second.drive.counts.records, 0);
      expect(second.drive.toBringIn, 0);
    });

    test('a summary found for one account cannot be restored into another', () async {
      final device = _scenario();
      final first = (await device.rig.pastData.look())!;
      becomeOther(device);
      final before = device.state();
      final outcome = await device.rig.pastData.restorePastData(first);
      expect(outcome.end, RestoreEnd.cancelled);
      device.expectUntouchedSince(before, reason: 'restore of another account\'s summary');
      expect(await device.rig.settings.pastDataChoice(otherOwner), '');
    });

    test('a choice, and the deletions remembered, belong to the account that made them',
        () async {
      final device = _scenario();
      expect((await device.rig.reset.startFresh()).end, ResetEnd.completed);
      expect(await device.rig.settings.pastDataChoice(sampleOwner), 'startedFresh');
      becomeOther(device);
      expect(await device.rig.settings.pastDataChoice(otherOwner), '');
      expect(await device.rig.tombstones.known(otherOwner), isEmpty);
      expect(await device.rig.pastData.checkAfterSignIn(), PastDataSignInCheck.asked);
      device.rig.signInAs(sampleOwner, token: fakeToken);
      expect(await device.rig.pastData.checkAfterSignIn(), PastDataSignInCheck.alreadyChosen);
    });

    // BUG: lib/services/backup/account_reset_service.dart:385 (_replaceBackup)
    // Expected: Start fresh on one account leaves a Drive backup made from
    // another account alone (the sheet itself says "it is left alone").
    // Actual: with any backup file in Drive it writes this account's empty
    // backup over nutrition-backup.json, destroying the other account's.
    test('Start fresh leaves another account\'s backup in the same Drive untouched', () async {
      final device = HookedRig();
      final others = BackupCodec.encode(othersBackup());
      device.drive
        ..put(_latest, others)
        ..put(_oldDated, others);
      final outcome = await device.rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.backup, BackupAfterReset.otherAccount);
      expect(describeResetOutcome(outcome), contains('made from another account'));
      expect(device.account.meals, isEmpty);
      expect(device.drive.contentOf(_latest), others);
      expect(device.drive.contentOf(_oldDated), others);
      // The other account's records were not copied into this one's safety copy.
      final copy = device.drive.contentOf(outcome.safetyCopyName!)!;
      expect(copy, isNot(contains(otherOwner)));
      expect(heldByFile(copy), heldByRecords(sampleAccount().records));
    });

    // BUG: lib/services/backup/account_reset_service.dart:351 (_saveSafetyCopy)
    // Expected: only this account's own safety copies count toward the
    // newest three and are removed beyond them. Actual: every
    // before-reset file in the folder is counted, so another account's
    // safety copies are deleted.
    test('Start fresh never removes another account\'s safety copies', () async {
      final device = HookedRig();
      final others = BackupCodec.encode(othersBackup());
      final theirs = [for (var n = 0; n < 4; n++) beforeResetName(n)];
      for (final name in theirs) {
        device.drive.put(name, others);
      }
      for (var run = 0; run < 5; run++) {
        device.rig.clock.now = device.rig.clock.now.add(const Duration(hours: 1));
        device.account.meals.add(sampleMeal('again$run'));
        expect((await device.rig.reset.startFresh()).end, ResetEnd.completed, reason: 'run $run');
      }
      for (final name in theirs) {
        expect(device.drive.contentOf(name), others, reason: name);
      }
      expect(device.safetyCopies, hasLength(4 + AccountResetService.safetyCopiesKept));
    });

    test('a safety copy that cannot be read, or names no account, is never removed', () async {
      final device = HookedRig();
      final unknown = {
        beforeResetName(0): '{}',
        beforeResetName(1): 'damaged',
        beforeResetName(2): BackupCodec.encode(sampleSnapshot(hydration: [sampleWater('2026-01-01', 250)])),
        beforeResetName(3): '',
      };
      unknown.forEach(device.drive.put);
      for (var run = 0; run < 5; run++) {
        device.rig.clock.now = device.rig.clock.now.add(const Duration(hours: 1));
        device.account.meals.add(sampleMeal('again$run'));
        expect((await device.rig.reset.startFresh()).end, ResetEnd.completed, reason: 'run $run');
      }
      unknown.forEach((name, content) => expect(device.drive.contentOf(name), content));
      expect(device.safetyCopies, hasLength(4 + AccountResetService.safetyCopiesKept));
    });

    test('on a shared device, one account\'s Start fresh changes nothing kept for the other',
        () async {
      final storage = HookedSettingsStore();
      final first = _scenario(storage: storage);
      await first.rig.pastData.restorePastData((await first.rig.pastData.look())!);
      await first.rig.tombstones.add(sampleOwner, BackupCollection.meals, '${sampleOwner}_meal_x');
      final kept = {
        for (final entry in storage.values.entries)
          entry.key: (jsonDecode(entry.value) as Map)[sampleOwner],
      };

      final second = HookedRig(
        storage: storage,
        account: sampleAccount(owner: otherOwner),
      );
      expect((await second.rig.reset.startFresh()).end, ResetEnd.completed);
      expect(await second.rig.settings.pastDataChoice(otherOwner), 'startedFresh');
      for (final entry in kept.entries) {
        if (entry.value == null) continue;
        expect(
          (jsonDecode(storage.values[entry.key]!) as Map)[sampleOwner],
          entry.value,
          reason: entry.key,
        );
      }
      expect(await first.rig.settings.pastDataChoice(sampleOwner), 'restored');
      // And the first account's records were never in reach of the second.
      expect(first.account.erased, isEmpty);
    });
  });

  group('Restore past data', () {
    test('keeps every account record and never writes an older copy over a newer one', () async {
      final account = HookedAccount(
        profile: profileOf(sampleOwner, updatedAt: '2026-12-27T00:00:00.000Z'),
        meals: [sampleMeal('1', calories: 111)],
        hydration: [sampleWater('2026-12-20', 900, updatedAt: '2026-12-26T00:00:00.000Z')],
        bodyMetrics: [sampleMetric('1', weightKg: 68, recordedAt: '2026-12-26T00:00:00.000Z')],
        savedFoods: [sampleFood('1')],
      );
      final device = HookedRig(account: account);
      device.rig.putLatest(sampleSnapshot(
        createdAtUtc: '2026-12-25T00:00:00.000Z',
        profile: profileOf(sampleOwner, updatedAt: '2026-12-20T00:00:00.000Z')
            .copyWith(dailyCalorieGoal: 999),
        meals: [sampleMeal('1', calories: 999), sampleMeal('2')],
        hydration: [
          sampleWater('2026-12-20', 100, updatedAt: '2026-12-21T00:00:00.000Z'),
          sampleWater('2026-12-22', 400),
        ],
        bodyMetrics: [sampleMetric('1', weightKg: 99, recordedAt: '2026-12-21T00:00:00.000Z')],
        savedFoods: [sampleFood('1'), sampleFood('2')],
      ));
      final before = heldByRecords(account.records);
      final summary = (await device.rig.pastData.look())!;
      final outcome = await device.rig.pastData.restorePastData(summary);
      expect(outcome.end, RestoreEnd.completed);
      expect(account.writes, unorderedEquals([
        'meal ${sampleOwner}_meal_2',
        'water 2026-12-22',
        'food ${sampleOwner}_food_2',
      ]));
      final after = heldByRecords(account.records);
      for (final list in before.keys) {
        expect(after[list], containsAll(before[list]!), reason: list);
      }
      expect(account.profile!.dailyCalorieGoal, isNot(999));
      expect(await device.rig.settings.pastDataChoice(sampleOwner), 'restored');
    });

    test('run again after it completed, it writes nothing and duplicates nothing', () async {
      final device = _scenario();
      final summary = (await device.rig.pastData.look())!;
      expect((await device.rig.pastData.restorePastData(summary)).written, 4);
      final writes = device.account.writes.length;
      await device.rig.pastData.restorePastData(summary);
      await device.rig.pastData.restorePastData((await device.rig.pastData.look())!);
      expect(device.account.writes, hasLength(writes));
      expect(sortedIds(device.account.meals).toSet(), hasLength(device.account.meals.length));
      expect(heldByRecords(device.account.records), heldByRecords(_everything()));
    });

    test('a write that fails stops it; the second run finishes with no duplicates', () async {
      for (var failAt = 1; failAt <= 4; failAt++) {
        final device = _scenario();
        final summary = (await device.rig.pastData.look())!;
        device.account.failOnWrite = failAt;
        final first = await device.rig.pastData.restorePastData(summary);
        expect(first.end, RestoreEnd.failed, reason: 'write $failAt');
        expect(first.written, failAt - 1);
        expect(await device.rig.settings.pastDataChoice(sampleOwner), '');
        final second = await device.rig.pastData.restorePastData(summary);
        expect(second.end, RestoreEnd.completed);
        expect(first.written + second.written, 4, reason: 'write $failAt');
        expect(heldByRecords(device.account.records), heldByRecords(_everything()));
        expect(await device.rig.settings.pastDataChoice(sampleOwner), 'restored');
      }
    });

    test('recorded deletions and a backup made from another account are never brought in',
        () async {
      final device = _scenario();
      await device.rig.tombstones.add(sampleOwner, BackupCollection.meals, '${sampleOwner}_meal_7');
      final summary = (await device.rig.pastData.look())!;
      await device.rig.pastData.restorePastData(summary);
      expect(sortedIds(device.account.meals), isNot(contains('${sampleOwner}_meal_7')));

      final other = HookedRig();
      other.rig.putLatest(sampleBackup(owner: otherOwner));
      final theirs = (await other.rig.pastData.look())!;
      expect(theirs.drive.check, DriveCheck.otherAccount);
      final outcome = await other.rig.pastData.restorePastData(theirs);
      expect(outcome.written, 0);
      expect(other.account.writes, isEmpty);
    });

    // BUG: lib/services/backup/restore_service.dart:250 (restore) and
    // lib/services/backup/past_data_service.dart:110 (restorePastData).
    // Expected: while the account's records have not all arrived, a
    // restore writes nothing, because a record that only looks missing
    // would be overwritten by the backup's older copy. Actual: it writes
    // every backup record the half-loaded account seems to lack, and
    // records the choice. (Start fresh already refuses in this state.)
    test('while the account\'s records are still loading, nothing is written over them',
        () async {
      final device = _scenario();
      device.account.hasAllRecords = false;
      final summary = await device.rig.pastData.look();
      final outcome = summary == null
          ? null
          : await device.rig.pastData.restorePastData(summary);
      expect(device.account.writes, isEmpty);
      expect(outcome?.end, isNot(RestoreEnd.completed));
      expect(await device.rig.settings.pastDataChoice(sampleOwner), '');
      if (outcome != null) {
        expect(AccountNotice.restoreOutcome(outcome), contains('have not finished loading'));
      }
      // Once they have all arrived, the same summary restores.
      device.account.hasAllRecords = true;
      final later = await device.rig.pastData.restorePastData(summary!);
      expect(later.end, RestoreEnd.completed);
      expect(later.written, 4);
    });
  });

  group('after Start fresh, what was deleted is not offered back', () {
    Future<HookedRig> afterReset() async {
      final device = _scenario();
      device.drive.put(beforeResetName(0), BackupCodec.encode(sampleBackup()));
      expect((await device.rig.reset.startFresh()).end, ResetEnd.completed);
      return device;
    }

    test('on this device: not by the look, the restore offer or the next sign-in', () async {
      final device = await afterReset();
      expect(device.drive.names, containsAll([_latest, _oldDated, beforeResetName(0)]));
      expect(_recordsIn(device.decoded(_oldDated)!), greaterThan(0), reason: 'an old copy is there');

      final summary = (await device.rig.pastData.look())!;
      expect(summary.hasPastData, isFalse);
      expect(summary.account.records, 0);
      expect(summary.drive.counts.records, 0);
      expect(summary.drive.toBringIn, 0);
      final offer = await device.rig.restore.findOffer();
      expect(offer.kind, isNot(RestoreOfferKind.available));
      expect(offer.plan?.total ?? 0, 0);
      expect(await device.rig.pastData.checkAfterSignIn(), PastDataSignInCheck.alreadyChosen);
      await device.rig.restore.checkAfterSignIn();
      expect(device.rig.restore.pendingOffer.value, isNull);
      expect(device.rig.pastData.pending.value, isNull);
    });

    test('on a second device that signs in later', () async {
      final first = await afterReset();
      final second = HookedRig(account: first.account, drive: first.drive);
      expect(await second.rig.pastData.checkAfterSignIn(), PastDataSignInCheck.nothingFound);
      expect(second.rig.pastData.pending.value, isNull);
      await second.rig.restore.checkAfterSignIn();
      expect(second.rig.restore.pendingOffer.value, isNull);
      final offer = await second.rig.restore.findOffer();
      expect(offer.kind, isNot(RestoreOfferKind.available));
      final summary = (await second.rig.pastData.look())!;
      expect(summary.drive.counts.records, 0);
      expect(second.account.writes, isEmpty);
    });

    test('nor after a later backup from either device', () async {
      final first = await afterReset();
      final second = HookedRig(account: first.account, drive: first.drive);
      first.account.meals.add(sampleMeal('new'));
      await second.rig.backup.setEnabled(true);
      expect(await second.rig.backup.backUpNow(), isTrue);
      final latest = second.decoded(_latest)!;
      expect(sortedIds(latest.meals), ['${sampleOwner}_meal_new']);
      for (final device in [first, second]) {
        final offer = await device.rig.restore.findOffer();
        expect(offer.plan?.total ?? 0, 0);
      }
    });

    test('two phones of the app sharing one Drive', () async {
      final drive = FakeDrive();
      final first = appStore(drive: drive);
      await first.loadDeviceSettings();
      await first.logFood(food: bowl(), mealType: MealType.lunch);
      await first.logFood(food: bowl(name: 'Second Bowl'), mealType: MealType.dinner);
      await first.addWater(750);
      await first.backup.setEnabled(true);
      expect(await first.backup.backUpNow(), isTrue);
      // An older dated copy and an earlier safety copy with the same records.
      final full = drive.contentOf(_latest)!;
      drive
        ..put(_oldDated, full)
        ..put(beforeResetName(0), full);
      expect((await first.accountReset.startFresh()).end, ResetEnd.completed);
      expect(first.allMeals, isEmpty);

      final second = appStore(drive: drive);
      await second.loadDeviceSettings();
      await second.checkForPastData();
      expect(second.pastData.pending.value, isNull);
      expect(second.restore.pendingOffer.value, isNull);
      expect((await second.restore.findOffer()).kind, isNot(RestoreOfferKind.available));
      expect(second.allMeals, isEmpty);
      // The first phone is not asked again either.
      await first.checkForPastData();
      expect(first.pastData.pending.value, isNull);
      expect(first.restore.pendingOffer.value, isNull);
    });
  });

  group('interrupted and repeated runs of Start fresh', () {
    /// After a first run that may have failed anywhere, a second run with
    /// nothing failing must finish the job.
    Future<void> expectSecondRunFinishes(HookedRig device, String why) async {
      final second = await device.rig.reset.startFresh();
      expect(second.end, ResetEnd.completed, reason: why);
      expect(second.deleted, second.total, reason: why);
      final records = device.account.records;
      expect(
        records.meals.length +
            records.hydration.length +
            records.bodyMetrics.length +
            records.savedFoods.length +
            device.account.alerts.length,
        0,
        reason: why,
      );
      expect(records.profile!.dailyCalorieGoal, UserProfile.defaults().dailyCalorieGoal);
      final removed = device.account.erased.where((e) => e != 'profile').toList();
      expect(removed.toSet(), hasLength(removed.length), reason: '$why: removed twice');
      expect(removed, hasLength(7), reason: why);
      expect(_recordsIn(device.decoded(_latest)!), 0, reason: why);
      expect(await device.rig.settings.pastDataChoice(sampleOwner), 'startedFresh', reason: why);
      expect(await device.rig.settings.resetSafetyCopy(sampleOwner), '', reason: why);
      expect(
        device.safetyCopies.any(
          (name) => fileHoldsAll(device.drive.contentOf(name)!, _everything()),
        ),
        isTrue,
        reason: '$why: no safety copy in Drive holds everything that was there',
      );
      final again = (await device.rig.pastData.look())!;
      expect(again.hasPastData, isFalse, reason: why);
    }

    test('a Drive request that fails at any step, then a second run', () async {
      final clean = _scenario();
      await clean.rig.reset.startFresh();
      final requests = clean.drive.calls.length;
      for (var i = 0; i < requests; i++) {
        final device = _scenario();
        device.drive.failAt[i] = DriveFailure.offline;
        final first = await device.rig.reset.startFresh();
        device.rig.clock.now = device.rig.clock.now.add(const Duration(minutes: 5));
        if (first.end == ResetEnd.completed) continue;
        await expectSecondRunFinishes(device, 'offline at request $i (${first.end.name})');
      }
    });

    test('a removal of any kind that fails (the profile reset too), then a second run',
        () async {
      for (var failAt = 1; failAt <= 8; failAt++) {
        final device = _scenario();
        device.account.failOnErase = failAt;
        final first = await device.rig.reset.startFresh();
        expect(first.end, ResetEnd.failed, reason: 'removal $failAt');
        expect(first.failedStep, ResetStep.deleting);
        expect(first.deleted, failAt - 1);
        expect(first.total, 8);
        expect(await device.rig.settings.pastDataChoice(sampleOwner), '');
        expect(describeResetOutcome(first), contains('after deleting ${failAt - 1} of 8 records'));
        device.rig.clock.now = device.rig.clock.now.add(const Duration(minutes: 5));
        await expectSecondRunFinishes(device, 'removal $failAt failed');
      }
    });

    test('the backup that cannot be replaced, then a second run', () async {
      final device = _scenario();
      var uploads = 0;
      device.drive.afterCall = (_, call) {
        // Once the safety copy is up, every later upload fails.
        if (call.startsWith('upload') && uploads++ == 0) {
          device.drive.failAlways['upload'] = DriveFailure.server;
        }
      };
      final first = await device.rig.reset.startFresh();
      expect(first.end, ResetEnd.failed);
      expect(first.failedStep, ResetStep.backup);
      expect(describeResetOutcome(first), contains('could not be replaced'));
      expect(await device.rig.settings.pastDataChoice(sampleOwner), '');
      device.drive
        ..afterCall = null
        ..failAlways.clear();
      device.rig.clock.now = device.rig.clock.now.add(const Duration(minutes: 5));
      await expectSecondRunFinishes(device, 'backup not replaced');
    });

    // BUG: lib/services/backup/account_reset_service.dart:317 (_saveSafetyCopy)
    // Expected: running Start fresh again on the emptied account keeps the
    // safety copy that holds the deleted records. Actual: every further
    // run saves a new "safety copy" of nothing but the default profile,
    // and after three of them the newest-three rule deletes the real one.
    test('run again and again after it completed: nothing more is removed, and the copy stays',
        () async {
      final device = _scenario();
      final first = await device.rig.reset.startFresh();
      final copy = first.safetyCopyName!;
      final removed = device.account.erased.where((e) => e != 'profile').length;
      for (var run = 0; run < 5; run++) {
        device.rig.clock.now = device.rig.clock.now.add(const Duration(hours: 1));
        final again = await device.rig.reset.startFresh();
        expect(again.end, ResetEnd.completed, reason: 'run $run');
        expect(device.account.erased.where((e) => e != 'profile'), hasLength(removed));
        expect(device.drive.names, contains(copy), reason: 'after run $run');
        expect(fileHoldsAll(device.drive.contentOf(copy)!, _everything()), isTrue);
      }
      expect(_recordsIn(device.decoded(_latest)!), 0);
    });

    test('an account with only goals of its own still gets its safety copy', () async {
      final device = HookedRig(
        account: HookedAccount(profile: profileOf(sampleOwner).copyWith(dailyCalorieGoal: 1800)),
      );
      final outcome = await device.rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.safetyCopy, SafetyCopyState.saved);
      expect(device.decoded(outcome.safetyCopyName!)!.profile!.dailyCalorieGoal, 1800);
      expect(device.account.profile!.dailyCalorieGoal, UserProfile.defaults().dailyCalorieGoal);
      expect(device.account.profile!.isDefault, isTrue);
    });

    test('of many runs with records, the newest three safety copies are kept', () async {
      final device = _scenario();
      final names = <String>[];
      for (var run = 0; run < 6; run++) {
        device.rig.clock.now = device.rig.clock.now.add(const Duration(hours: 1));
        device.account.meals.add(sampleMeal('run$run'));
        final outcome = await device.rig.reset.startFresh();
        expect(outcome.end, ResetEnd.completed);
        names.add(outcome.safetyCopyName!);
        expect(
          sortedIds(device.decoded(names.last)!.meals),
          contains('${sampleOwner}_meal_run$run'),
        );
      }
      expect(names.toSet(), hasLength(6));
      expect(device.safetyCopies, names.sublist(3));
      expect(device.drive.names, containsAll([_latest, _oldDated]));
    });

    test('the full copy of an unfinished run outlives the newest-three rule', () async {
      final device = _scenario();
      device.account.failOnErase = 3;
      final first = await device.rig.reset.startFresh();
      expect(first.end, ResetEnd.failed);
      final full = device.safetyCopies.single;
      for (var run = 0; run < 5; run++) {
        device.rig.clock.now = device.rig.clock.now.add(const Duration(hours: 1));
        device.account.failOnErase = device.account.erased.length + 1;
        expect((await device.rig.reset.startFresh()).end, ResetEnd.failed);
        expect(device.drive.names, contains(full), reason: 'after interrupted run $run');
      }
      expect(fileHoldsAll(device.drive.contentOf(full)!, _everything()), isTrue);
    });

    test('safety copies are never offered by the automatic check or read as a backup', () async {
      final device = HookedRig(account: HookedAccount());
      for (var n = 0; n < 5; n++) {
        device.drive.put(beforeResetName(n), BackupCodec.encode(sampleBackup()));
      }
      expect(await device.rig.pastData.checkAfterSignIn(), PastDataSignInCheck.nothingFound);
      expect((await device.rig.restore.findOffer()).kind, RestoreOfferKind.noBackup);
      await device.rig.restore.checkAfterSignIn();
      expect(device.rig.restore.pendingOffer.value, isNull);
      expect(device.drive.calls.where((c) => c.contains('before-reset')), isEmpty);
    });

    test('a backup run keeps seven dated copies and leaves every safety copy alone', () async {
      final device = HookedRig();
      final old = BackupCodec.encode(sampleBackup());
      for (var day = 10; day < 19; day++) {
        device.drive.put(DriveBackupFile.datedNameFor('2026-12-$day'), old);
      }
      final copies = [for (var n = 0; n < 5; n++) beforeResetName(n)];
      for (final name in copies) {
        device.drive.put(name, old);
      }
      await device.rig.backup.setEnabled(true);
      expect(await device.rig.backup.backUpNow(), isTrue);
      final dated = [
        for (final name in device.drive.names)
          if (DriveBackupFile(id: '', name: name).dateKey != null) name,
      ];
      expect(dated, hasLength(BackupService.datedCopiesKept));
      expect(dated.first, DriveBackupFile.datedNameFor('2026-12-13'));
      expect(device.safetyCopies, copies);
      for (final name in copies) {
        expect(device.drive.contentOf(name), old);
      }
    });
  });

  group('when the sheet appears after a sign-in', () {
    Future<PastDataSignInCheck> check(HookedRig device) => device.rig.pastData.checkAfterSignIn();

    test('an empty account with an empty Drive is not asked', () async {
      final device = HookedRig(account: HookedAccount());
      expect(await check(device), PastDataSignInCheck.nothingFound);
      expect(device.rig.pastData.pending.value, isNull);
      expect(device.drive.files, isEmpty, reason: 'the check creates nothing in Drive');
    });

    test('records in the account only', () async {
      final device = HookedRig();
      expect(await check(device), PastDataSignInCheck.asked);
      final summary = device.rig.pastData.pending.value!;
      expect(summary.account.meals, 2);
      expect(summary.account.waterDays, 1, reason: 'a day with no water is not counted');
      expect(summary.account.bodyMetrics, 1);
      expect(summary.account.savedFoods, 1);
      expect(summary.account.alerts, 1);
      expect(summary.account.firstDay, '2026-11-03');
      expect(summary.account.lastDay, '2026-12-20');
      expect(summary.drive.check, DriveCheck.none);
    });

    test('records in the Drive backup only', () async {
      final device = HookedRig(account: HookedAccount());
      device.rig.putLatest(sampleBackup());
      expect(await check(device), PastDataSignInCheck.asked);
      final summary = device.rig.pastData.pending.value!;
      expect(summary.account.records, 0);
      expect(summary.drive.check, DriveCheck.found);
      expect(summary.drive.counts.meals, 2);
      expect(summary.drive.counts.records, 5);
      expect(summary.drive.toBringIn, 6, reason: 'five records and the profile');
    });

    test('records in both: each place is counted by itself', () async {
      final device = _scenario();
      expect(await check(device), PastDataSignInCheck.asked);
      final summary = device.rig.pastData.pending.value!;
      expect(summary.account.records, 5);
      expect(summary.drive.counts.records, 5);
      expect(summary.drive.toBringIn, 4);
      expect(summary.drive.backupCreatedAtUtc, sampleBackup().createdAtUtc);
    });

    test('Drive not connected: the account is still checked', () async {
      final withRecords = HookedRig(token: null);
      expect(await check(withRecords), PastDataSignInCheck.asked);
      expect(withRecords.rig.pastData.pending.value!.drive.check, DriveCheck.notConnected);
      expect(withRecords.drive.calls, isEmpty);
      final empty = HookedRig(token: null, account: HookedAccount());
      expect(await check(empty), PastDataSignInCheck.nothingFound);
    });

    test('a Drive error is told apart from "no backup", and is not remembered', () async {
      for (final failure in _driveFailures.where((f) => f != DriveFailure.unauthorized)) {
        final device = _scenario();
        device.drive.failNext['list'] = failure;
        expect(await check(device), PastDataSignInCheck.asked, reason: failure.name);
        final summary = device.rig.pastData.pending.value!;
        expect(summary.drive.check, DriveCheck.failed, reason: failure.name);
        expect(summary.drive.failure, failure);
        expect(summary.drive.wasChecked, isFalse);
      }
      final empty = HookedRig(account: HookedAccount());
      empty.rig.putLatest(sampleBackup());
      empty.drive.failNext['download'] = DriveFailure.offline;
      expect(await check(empty), PastDataSignInCheck.nothingFound);
      expect(await empty.rig.settings.pastDataChoice(sampleOwner), '');
      expect(await check(empty), PastDataSignInCheck.asked, reason: 'the next sign-in finds it');
    });

    test('a backup that cannot be read is not past data, and is said to be unreadable', () async {
      final empty = HookedRig(account: HookedAccount());
      empty.drive.put(_latest, '{"not":"a backup"}');
      expect(await check(empty), PastDataSignInCheck.nothingFound);
      final device = HookedRig();
      device.drive.put(_latest, 'damaged');
      expect(await check(device), PastDataSignInCheck.asked);
      expect(device.rig.pastData.pending.value!.drive.check, DriveCheck.unreadable);
    });

    test('a backup made from another account is not past data of this one', () async {
      final empty = HookedRig(account: HookedAccount());
      empty.rig.putLatest(sampleBackup(owner: otherOwner));
      expect(await check(empty), PastDataSignInCheck.nothingFound);
      final look = (await empty.rig.pastData.look())!;
      expect(look.drive.check, DriveCheck.otherAccount);
      expect(look.drive.counts.records, 0);
    });

    test('a profile alone, or alerts alone, are not past data', () async {
      final profileOnly = HookedRig(account: HookedAccount(profile: profileOf(sampleOwner)));
      expect(await check(profileOnly), PastDataSignInCheck.nothingFound);
      final alertsOnly = HookedRig(account: HookedAccount(alerts: ['a1', 'a2']));
      expect(await check(alertsOnly), PastDataSignInCheck.nothingFound);
      final emptyDays = HookedRig(
        account: HookedAccount(hydration: [sampleWater('2026-12-20', 0)]),
      );
      expect(await check(emptyDays), PastDataSignInCheck.nothingFound);
    });

    test('"Not now" is not remembered: every later sign-in asks again', () async {
      final device = _scenario();
      for (var signIn = 0; signIn < 3; signIn++) {
        expect(await check(device), PastDataSignInCheck.asked);
        device.rig.pastData.clearPending();
        device.rig.signInAs(null);
        device.rig.signInAs(sampleOwner, token: fakeToken);
      }
      expect(device.storage.values[DeviceSettings.pastDataChoiceKey], isNull);
    });

    test('a choice is remembered for that account on that device only', () async {
      final storage = HookedSettingsStore();
      final device = _scenario(storage: storage);
      await device.rig.pastData.restorePastData((await device.rig.pastData.look())!);
      expect(await check(device), PastDataSignInCheck.alreadyChosen);
      expect(device.rig.pastData.pending.value, isNull);

      // The app is closed and opened again on the same device.
      final reopened = HookedRig(storage: storage, account: device.account, drive: device.drive);
      expect(await check(reopened), PastDataSignInCheck.alreadyChosen);

      // Another device has its own settings, so it asks.
      final other = HookedRig(account: device.account, drive: device.drive);
      expect(await check(other), PastDataSignInCheck.asked);

      // Another account on the first device is asked too.
      reopened.rig.signInAs(otherOwner, token: fakeTokenB);
      reopened.account
        ..meals.clear()
        ..meals.add(sampleMeal('b1', owner: otherOwner));
      expect(await check(reopened), PastDataSignInCheck.asked);
    });

    test('a session restored when the app starts is not asked', () async {
      final drive = FakeDrive();
      final storage = MemorySettingsStore();
      final earlier = appStore(drive: drive, settings: storage);
      await earlier.loadDeviceSettings();
      await earlier.logFood(food: bowl(), mealType: MealType.lunch);
      await earlier.backup.setEnabled(true);
      await earlier.backup.backUpNow();
      final calls = drive.calls.length;

      final store = appStore(drive: drive, settings: storage);
      await store.loadDeviceSettings();
      await settle();
      expect(store.pastData.pending.value, isNull);
      expect(store.restore.pendingOffer.value, isNull);
      expect(store.signInNotice.value, isNull);
      expect(drive.calls, hasLength(calls), reason: 'Drive is not looked at on start');
    });

    test('nobody signed in: nothing is looked at', () async {
      final device = _scenario();
      device.rig.signInAs(null);
      expect(await check(device), PastDataSignInCheck.stopped);
      expect(await device.rig.pastData.look(), isNull);
      expect(device.drive.calls, isEmpty);
    });
  });

  group('edges', () {
    test('nothing at all: Start fresh completes, removes nothing and creates nothing', () async {
      final device = HookedRig(account: HookedAccount());
      final summary = (await device.rig.pastData.look())!;
      expect(summary.hasPastData, isFalse);
      expect(summary.canStartFresh, isFalse);
      final outcome = await device.rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.deleted, 0);
      expect(outcome.total, 0);
      expect(outcome.safetyCopy, SafetyCopyState.nothingToSave);
      expect(device.account.erased, isEmpty);
      expect(device.drive.files, isEmpty);
    });

    test('a single record', () async {
      final device = HookedRig(account: HookedAccount(meals: [sampleMeal('only')]));
      final summary = (await device.rig.pastData.look())!;
      expect(summary.account.records, 1);
      expect(summary.account.firstDay, summary.account.lastDay);
      final outcome = await device.rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.deleted, 1);
      expect(sortedIds(device.decoded(outcome.safetyCopyName!)!.meals), ['${sampleOwner}_meal_only']);
      expect(device.account.meals, isEmpty);
    });

    test('2,500 records: all are copied and removed, in reasonable time, and none comes back',
        () async {
      const count = 2500;
      final meals = manyMeals(count);
      final device = HookedRig(account: HookedAccount(profile: profileOf(sampleOwner), meals: meals));
      final full = BackupCodec.encode(sampleSnapshot(profile: profileOf(sampleOwner), meals: meals));
      device.drive
        ..put(_latest, full)
        ..put(_oldDated, full);
      final watch = Stopwatch()..start();
      final summary = (await device.rig.pastData.look())!;
      expect(summary.account.meals, count);
      expect(summary.drive.counts.meals, count);
      expect(summary.drive.toBringIn, 0);
      var steps = 0;
      final outcome = await device.rig.reset.startFresh(onProgress: (_) => steps++);
      watch.stop();
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.deleted, count + 1);
      expect(steps, greaterThanOrEqualTo(count));
      expect(watch.elapsed, lessThan(const Duration(seconds: 30)));
      expect(device.account.meals, isEmpty);
      expect(device.decoded(outcome.safetyCopyName!)!.meals, hasLength(count));

      // The deletion memory holds 2,000; the 500 beyond it must not come
      // back either, here or on a second device.
      final known = await device.rig.tombstones.known(sampleOwner);
      expect(known, hasLength(BackupSnapshot.maxTombstones));
      final latest = device.decoded(_latest)!;
      expect(latest.meals, isEmpty);
      expect(latest.deleted.length, lessThanOrEqualTo(BackupSnapshot.maxTombstones));
      for (final later in [device, HookedRig(account: device.account, drive: device.drive)]) {
        final after = (await later.rig.pastData.look())!;
        expect(after.hasPastData, isFalse);
        expect(after.drive.toBringIn, 0);
        expect((await later.rig.restore.findOffer()).plan?.total ?? 0, 0);
      }
      // Restore of the same size, on a new account, for comparison.
      final fresh = HookedRig(account: HookedAccount());
      fresh.drive.put(_latest, full);
      final restored = await fresh.rig.pastData.restorePastData((await fresh.rig.pastData.look())!);
      expect(restored.written, count + 1);
      expect(sortedIds(fresh.account.meals), sortedIds(meals));
    });

    test('future dates, bad dates, empty water days, huge text and several years', () async {
      final huge = 'x' * 200000;
      // Records as the app loads them: whatever the stored text, a day is
      // a real day and nothing is longer than the app allows.
      MealEntry loaded(String suffix, Map<String, dynamic> stored) => MealEntry.fromMap(
            '${sampleOwner}_meal_$suffix',
            {...sampleMeal(suffix).toMap(), ...stored},
          );
      final account = HookedAccount(
        meals: [
          sampleMeal('future', dateKey: '2031-05-05', loggedAt: '2031-05-05T10:00:00.000Z'),
          sampleMeal('old', dateKey: '2019-01-01', loggedAt: '2019-01-01T10:00:00.000Z'),
          loaded('bad', {'dateKey': 'not-a-date'}),
          loaded('blank', {'dateKey': '', 'loggedAt': ''}),
          loaded('huge', {'foodName': huge, 'brand': huge, 'servingLabel': huge}),
        ],
        hydration: [
          sampleWater('2026-12-20', 0),
          sampleWater('2026-12-21', 0, updatedAt: ''),
          sampleWater('2027-01-01', 20000),
        ],
        bodyMetrics: [
          BodyMetric.fromMap('${sampleOwner}_bm_odd', {
            ...sampleMetric('odd').toMap(),
            'dateKey': '2026-13-45',
          }),
        ],
        savedFoods: [
          FoodItem(
            id: '${sampleOwner}_food_big',
            name: huge,
            source: FoodSource.custom,
            servingLabel: huge,
            calories: 180,
            proteinG: 6,
            carbsG: 24,
            fatG: 7,
          ),
        ],
      );
      // Days that are not days still count, and break nothing.
      final odd = PastDataCounts.of(AccountRecords(meals: [
        sampleMeal('a', dateKey: 'not-a-date'),
        sampleMeal('b', dateKey: ''),
        sampleMeal('c', dateKey: '2026-12-20'),
      ]));
      expect(odd.meals, 3);
      expect(() => AccountNotice.formatRange(odd.firstDay!, odd.lastDay!), returnsNormally);
      final counts = PastDataCounts.of(account.records);
      expect(counts.meals, 5);
      expect(counts.waterDays, 1);
      expect(counts.records, 8);
      expect(() => AccountNotice.formatRange(counts.firstDay!, counts.lastDay!), returnsNormally);
      expect(AccountNotice.formatRange('2019-01-01', '2031-05-05'), 'from 1 Jan 2019 to 5 May 2031');
      expect(AccountNotice.formatRange('2026-12-31', '2027-01-01'), 'from 31 Dec 2026 to 1 Jan 2027');
      expect(AccountNotice.formatRange('2026-12-30', '2026-12-31'), 'from 30 Dec to 31 Dec');
      expect(AccountNotice.formatRange('not-a-date', '2026-12-31'), '');

      final device = HookedRig(account: account);
      final summary = (await device.rig.pastData.look())!;
      expect(summary.hasPastData, isTrue);
      final outcome = await device.rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.safetyCopy, SafetyCopyState.saved);
      final copy = device.decoded(outcome.safetyCopyName!)!;
      expect(copy.meals, hasLength(5));
      expect(copy.hydration, hasLength(3));
      expect(copy.bodyMetrics, hasLength(1));
      expect(account.records.meals, isEmpty);
      expect(account.records.hydration, isEmpty);
      expect(account.erased.where((e) => e.startsWith('water')), hasLength(3));
    });

    test('an account whose only water days are empty: they are removed, nothing is offered',
        () async {
      final device = HookedRig(
        account: HookedAccount(hydration: [sampleWater('2026-12-20', 0)]),
      );
      final summary = (await device.rig.pastData.look())!;
      expect(summary.hasPastData, isFalse);
      final outcome = await device.rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(device.account.hydration, isEmpty);
    });
  });

  group('time zones', () {
    // Run with TZ=Pacific/Honolulu (UTC-10) and TZ=Asia/Singapore (UTC+8).
    final offset = DateTime(2026, 12, 31).timeZoneOffset;

    test('a safety copy is named by the UTC instant, whatever the local day', () {
      for (final local in [
        DateTime(2026, 12, 31, 23, 59, 59),
        DateTime(2027, 1, 1, 0, 0, 1),
        DateTime(2027, 1, 1, 0, 30),
      ]) {
        final utc = local.toUtc();
        String two(int n) => n.toString().padLeft(2, '0');
        final expected = 'nutrition-backup-before-reset-${utc.year}${two(utc.month)}${two(utc.day)}'
            'T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z.json';
        expect(DriveBackupFile.beforeResetNameFor(local), expected);
        expect(DriveBackupFile.beforeResetNameFor(utc), expected);
        expect(DriveBackupFile(id: '', name: expected).isBeforeReset, isTrue);
        expect(DriveBackupFile(id: '', name: expected).dateKey, isNull);
      }
      if (offset == const Duration(hours: 8)) {
        expect(
          DriveBackupFile.beforeResetNameFor(DateTime(2027, 1, 1, 0, 30)),
          'nutrition-backup-before-reset-20261231T163000Z.json',
        );
      }
      if (offset == const Duration(hours: -10)) {
        expect(
          DriveBackupFile.beforeResetNameFor(DateTime(2026, 12, 31, 23, 30)),
          'nutrition-backup-before-reset-20270101T093000Z.json',
        );
      }
    });

    test('runs either side of local midnight at New Year keep the newest copies', () async {
      final device = HookedRig(now: DateTime(2026, 12, 31, 23, 59, 50));
      device.rig.putLatest(sampleBackup());
      final names = <String>[];
      for (var run = 0; run < 5; run++) {
        device.account.meals.add(sampleMeal('tz$run'));
        final outcome = await device.rig.reset.startFresh();
        expect(outcome.end, ResetEnd.completed);
        names.add(outcome.safetyCopyName!);
        device.rig.clock.now = device.rig.clock.now.add(const Duration(seconds: 5));
      }
      expect(names, [...names]..sort(), reason: 'names sort by time across the year');
      expect(device.safetyCopies, names.sublist(2));
      // The replaced backup's dated copy is named by the local day.
      expect(device.drive.names, contains(DriveBackupFile.datedNameFor('2027-01-01')));
      expect(device.drive.names, contains(DriveBackupFile.datedNameFor('2026-12-31')));
    });

    test('record days are shown as recorded; a backup\'s time is shown in local time', () {
      final counts = PastDataCounts.of(AccountRecords(meals: [
        sampleMeal('a', dateKey: '2026-12-31', loggedAt: '2026-12-31T16:30:00.000Z'),
        sampleMeal('b', dateKey: '2027-01-01', loggedAt: '2027-01-01T09:30:00.000Z'),
      ]));
      expect(counts.firstDay, '2026-12-31');
      expect(counts.lastDay, '2027-01-01');

      const instant = '2026-12-31T16:30:00.000Z';
      final local = DateTime.parse(instant).toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      expect(AccountNotice.backupTime(instant), endsWith('at ${two(local.hour)}:${two(local.minute)}'));
      expect(AccountNotice.backupTime(instant), contains('${local.day} '));
      expect(AccountNotice.backupTime(instant), contains('${local.year}'));
      if (offset == const Duration(hours: 8)) {
        expect(AccountNotice.backupTime(instant), '1 Jan 2027 at 00:30');
      }
      if (offset == const Duration(hours: -10)) {
        expect(AccountNotice.backupTime(instant), '31 Dec 2026 at 06:30');
        expect(AccountNotice.backupTime('2027-01-01T09:30:00.000Z'), '31 Dec 2026 at 23:30');
      }
      // A time written without a zone is read as UTC, not as local time.
      expect(
        AccountNotice.backupTime('2026-12-31T16:30:00.000'),
        AccountNotice.backupTime(instant),
      );
    });

    test('a newer copy is judged in UTC, not by the look of the local clock time', () async {
      // The account's water was changed at 23:00 on 31 Dec in UTC-10. The
      // backup's copy says 00:30 on 1 Jan, but in UTC+8: sixteen and a
      // half hours earlier.
      final account = HookedAccount(
        hydration: [sampleWater('2026-12-31', 900, updatedAt: '2026-12-31T23:00:00.000-10:00')],
      );
      final device = HookedRig(account: account);
      device.rig.putLatest(sampleSnapshot(
        createdAtUtc: '2027-01-01T12:00:00.000Z',
        hydration: [sampleWater('2026-12-31', 100, updatedAt: '2027-01-01T00:30:00.000+08:00')],
      ));
      final summary = (await device.rig.pastData.look())!;
      await device.rig.pastData.restorePastData(summary);
      expect(account.hydration.single.waterMl, 900);
    });
  });

  group('nothing is logged', () {
    test('through the check, both choices, a failure and a second run', () async {
      const mealName = 'Secret Laksa Sample';
      final drive = HookedDrive();
      final store = appStore(
        drive: drive,
        secrets: MemorySecretStore(fakeGeminiKey),
        auth: FakeDriveAuth(token: fakeToken),
      );
      late ResetOutcome failed;
      late ResetOutcome completed;
      final lines = await capturePrints(() async {
        await store.loadDeviceSettings();
        await store.saveProfile(store.profile.copyWith(email: fakeEmail, displayName: 'Sample Person'));
        await store.logFood(food: bowl(name: mealName), mealType: MealType.lunch);
        await store.addWater(500);
        await store.backup.setEnabled(true);
        await store.backup.backUpNow();
        final backedUp = BackupCodec.decode(drive.contentOf(_latest)!).snapshot!;
        drive.put(
          _latest,
          BackupCodec.encode(sampleSnapshot(
            profile: backedUp.profile,
            meals: [...backedUp.meals, sampleMeal('extra', owner: 'local')],
          )),
        );
        await store.checkForPastData();
        final summary = store.pastData.pending.value ?? (await store.pastData.look())!;
        await store.pastData.restorePastData(summary);
        drive.failAlways['upload'] = DriveFailure.server;
        failed = await store.accountReset.startFresh();
        drive.failAlways.clear();
        completed = await store.accountReset.startFresh();
        await settle();
      });
      expect(failed.end, ResetEnd.safetyCopyNeeded);
      expect(completed.end, ResetEnd.completed);
      final ids = [for (final file in drive.files.values) ...RegExp(r'local_[A-Za-z0-9_]+').allMatches(file.content).map((m) => m.group(0)!)];
      expect(ids, isNotEmpty);
      for (final line in lines) {
        for (final secret in [fakeToken, fakeGeminiKey, fakeEmail, mealName, 'Sample Person', 'before-reset', ...ids]) {
          expect(line, isNot(contains(secret)));
        }
      }
      expect(lines, isEmpty, reason: 'neither flow has anything to print');
    });

    test('an outcome in words never names a record, an account or a token', () {
      const outcome = ResetOutcome(
        ResetEnd.failed,
        failedStep: ResetStep.deleting,
        deleted: 2,
        total: 9,
        safetyCopy: SafetyCopyState.saved,
        safetyCopyName: 'nutrition-backup-before-reset-20261228T101500Z.json',
      );
      final text = describeResetOutcome(outcome);
      expect(text, isNot(contains(sampleOwner)));
      expect(text, contains('2 of 9 records'));
    });
  });

  group('the sheet', () {
    /// A phone of the app with two meals, a day of water and a saved food.
    Future<({NutritionStore store, HookedDrive drive})> phone({
      String? token = fakeToken,
      bool withBackup = true,
    }) async {
      final drive = HookedDrive();
      final store = appStore(drive: drive, auth: FakeDriveAuth(token: token));
      await store.logFood(food: bowl(), mealType: MealType.lunch);
      await store.logFood(food: bowl(name: 'Second Bowl'), mealType: MealType.dinner);
      await store.addWater(500);
      await store.saveCustomFood(bowl(name: 'Oat Bar'));
      if (withBackup) {
        drive.put(
          _latest,
          BackupCodec.encode(sampleSnapshot(
            meals: [
              for (var i = 1; i <= 3; i++) sampleMeal('$i', owner: 'local', dateKey: '2026-11-0$i'),
            ],
          )),
        );
      }
      return (store: store, drive: drive);
    }

    Future<void> open(
      WidgetTester tester,
      NutritionStore store, {
      Size size = const Size(412, 915),
      double textScale = 1.0,
      Brightness brightness = Brightness.dark,
      PastDataSummary? summary,
    }) async {
      app.setWindow(tester, size);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: brightness == Brightness.dark
              ? AppTheme.dark(useGoogleFonts: false)
              : AppTheme.light(useGoogleFonts: false),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPastDataSheet(context, store, summary: summary),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Finder button(String label) =>
        find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>());

    void expectTouchTargets(WidgetTester tester, double width, String stage) {
      final sheet = find.byType(PastDataSheet);
      final buttons = find.descendant(of: sheet, matching: find.bySubtype<ButtonStyleButton>());
      final ticks = find.descendant(of: sheet, matching: find.byType(CheckboxListTile));
      expect(buttons, findsWidgets, reason: stage);
      for (final element in [...buttons.evaluate(), ...ticks.evaluate()]) {
        final size = element.size!;
        expect(size.height, greaterThanOrEqualTo(48), reason: '$stage: ${element.widget}');
        expect(size.width, greaterThanOrEqualTo(48), reason: '$stage: ${element.widget}');
        expect(size.width, lessThanOrEqualTo(width), reason: '$stage: ${element.widget}');
      }
    }

    for (final brightness in Brightness.values) {
      testWidgets('every step fits 320 dp at twice the text size (${brightness.name})',
          (tester) async {
        final device = await phone();
        await open(
          tester,
          device.store,
          size: const Size(320, 640),
          textScale: 2.0,
          brightness: brightness,
        );
        expect(find.text('Past data found'), findsOneWidget);
        expect(app.takeAllExceptions(tester), isEmpty, reason: 'found');
        expectTouchTargets(tester, 320, 'found');

        await tap(tester, 'Start fresh');
        expect(find.text('Delete everything and start fresh?'), findsOneWidget);
        expect(app.takeAllExceptions(tester), isEmpty, reason: 'confirm');
        expectTouchTargets(tester, 320, 'confirm');

        // The safety copy fails: back on the confirmation with the reason.
        device.drive.failAlways['upload'] = DriveFailure.rateLimited;
        await tap(tester, 'I understand this cannot be undone');
        await tap(tester, 'Delete and start fresh');
        await tester.pumpAndSettle();
        expect(find.textContaining('The safety copy could not be saved'), findsOneWidget);
        expect(find.text('Delete without a safety copy'), findsOneWidget);
        expect(app.takeAllExceptions(tester), isEmpty, reason: 'copy failed');
        expectTouchTargets(tester, 320, 'copy failed');
        expect(device.store.allMeals, hasLength(2));

        // In progress.
        device.drive.failAlways.clear();
        await tap(tester, 'Go back');
        await tap(tester, 'Start fresh');
        await tap(tester, 'I understand this cannot be undone');
        device.drive.gate = Completer<void>();
        await tap(tester, 'Delete and start fresh');
        expect(find.text('Starting fresh'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(app.takeAllExceptions(tester), isEmpty, reason: 'in progress');
        device.drive.gate!.complete();
        device.drive.gate = null;
        await tester.pumpAndSettle();

        expect(find.text('All done'), findsOneWidget);
        expect(find.textContaining('Everything was deleted.'), findsOneWidget);
        expect(app.takeAllExceptions(tester), isEmpty, reason: 'done');
        expectTouchTargets(tester, 320, 'done');
        expect(device.store.allMeals, isEmpty);
      });
    }

    testWidgets('the restore steps fit 320 dp at twice the text size', (tester) async {
      final device = await phone();
      await open(tester, device.store, size: const Size(320, 640), textScale: 2.0);
      await tap(tester, 'Restore past data');
      await tester.pumpAndSettle();
      expect(find.text('All done'), findsOneWidget);
      expect(find.textContaining('Restored 3 records.'), findsOneWidget);
      expect(app.takeAllExceptions(tester), isEmpty);
      expectTouchTargets(tester, 320, 'restored');
      expect(device.store.allMeals, hasLength(5));
    });

    testWidgets('odd dates, an unreadable backup time and very large counts do not break it',
        (tester) async {
      final device = await phone(withBackup: false);
      const summary = PastDataSummary(
        ownerId: 'local',
        account: PastDataCounts(
          meals: 123456,
          waterDays: 99999,
          bodyMetrics: 88888,
          savedFoods: 77777,
          alerts: 66666,
          hasProfile: true,
          firstDay: 'not-a-date',
          lastDay: '9999-99-99',
        ),
        drive: DrivePastData(
          DriveCheck.found,
          counts: PastDataCounts(meals: 100000, firstDay: '0001-01-01', lastDay: '9999-12-31'),
          backupCreatedAtUtc: 'never',
        ),
      );
      await open(
        tester,
        device.store,
        size: const Size(320, 640),
        textScale: 2.0,
        summary: summary,
      );
      expect(find.text('123456 meals'), findsOneWidget);
      expect(app.takeAllExceptions(tester), isEmpty);
      await tap(tester, 'Start fresh');
      expect(app.takeAllExceptions(tester), isEmpty);
    });

    testWidgets('nothing is deleted or written before "Delete and start fresh" is pressed',
        (tester) async {
      final device = await phone();
      final files = Map.of(device.drive.files);
      await open(tester, device.store);
      await tap(tester, 'Start fresh');
      await tap(tester, 'I understand this cannot be undone');
      await tap(tester, 'Go back');
      await tap(tester, 'Start fresh');
      await tap(tester, 'I understand this cannot be undone');
      expect(device.store.allMeals, hasLength(2));
      expect(device.store.savedFoods, hasLength(1));
      expect(device.store.selectedDayWaterMl, 500);
      expect(device.drive.files, files);
      expect(
        device.drive.calls.where((c) => c.startsWith('upload') || c.startsWith('delete')),
        isEmpty,
      );
    });

    testWidgets('"Delete and start fresh" stays off until the box is ticked', (tester) async {
      final device = await phone();
      await open(tester, device.store);
      await tap(tester, 'Start fresh');
      FilledButton delete() => tester.widget(button('Delete and start fresh'));
      expect(delete().onPressed, isNull);
      await tester.tap(button('Delete and start fresh'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(device.store.allMeals, hasLength(2));
      expect(find.text('Delete everything and start fresh?'), findsOneWidget);
      await tap(tester, 'I understand this cannot be undone');
      expect(delete().onPressed, isNotNull);
      await tap(tester, 'I understand this cannot be undone');
      expect(delete().onPressed, isNull, reason: 'unticked again');
    });

    testWidgets('with no Drive, both boxes are needed', (tester) async {
      final device = await phone(token: null, withBackup: false);
      await open(tester, device.store);
      await tap(tester, 'Start fresh');
      FilledButton delete() => tester.widget(button('Delete and start fresh'));
      await tap(tester, 'Delete without a safety copy');
      expect(delete().onPressed, isNull);
      await tap(tester, 'Delete without a safety copy');
      await tap(tester, 'I understand this cannot be undone');
      expect(delete().onPressed, isNull);
      await tap(tester, 'Delete without a safety copy');
      expect(delete().onPressed, isNotNull);
      expect(device.store.allMeals, hasLength(2));
    });

    testWidgets('the destructive choice is never the primary or default action', (tester) async {
      final device = await phone();
      await open(tester, device.store);
      final sheet = find.byType(PastDataSheet);
      final filled = find.descendant(of: sheet, matching: find.byType(FilledButton));
      expect(filled, findsOneWidget);
      expect(find.descendant(of: filled, matching: find.text('Restore past data')), findsOneWidget);
      expect(tester.widget(button('Start fresh')), isA<OutlinedButton>());
      // It comes last, below the two safe choices.
      final startFreshY = tester.getTopLeft(find.text('Start fresh')).dy;
      expect(tester.getTopLeft(find.text('Restore past data')).dy, lessThan(startFreshY));
      expect(tester.getTopLeft(find.text('Not now')).dy, lessThan(startFreshY));
      // Nothing in the sheet takes the keyboard focus by default, so Enter
      // or Space cannot trigger it.
      await tap(tester, 'Start fresh');
      final delete = tester.widget<FilledButton>(button('Delete and start fresh'));
      expect(delete.autofocus, isFalse);
      expect(delete.onPressed, isNull);
      expect(find.text('Go back'), findsOneWidget);
    });

    testWidgets('labels, ticks and progress are there for screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      final device = await phone();
      await open(tester, device.store);
      for (final label in ['Restore past data', 'Not now', 'Start fresh']) {
        expect(
          tester.getSemantics(button(label)),
          isSemantics(isButton: true, isEnabled: true, hasEnabledState: true, hasTapAction: true, isFocusable: true, hasFocusAction: true, label: label),
          reason: label,
        );
      }
      for (final heading in ['Past data found', 'In your account', 'In your Google Drive backup']) {
        expect(tester.getSemantics(find.text(heading)), isSemantics(isHeader: true, label: heading));
      }
      await tap(tester, 'Start fresh');
      expect(
        tester.getSemantics(find.byType(CheckboxListTile)),
        isSemantics(
          hasCheckedState: true,
          isChecked: false,
          hasTapAction: true,
          label: 'I understand this cannot be undone',
        ),
      );
      expect(
        tester.getSemantics(button('Delete and start fresh')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false, label: 'Delete and start fresh'),
      );
      await tap(tester, 'I understand this cannot be undone');
      device.drive.gate = Completer<void>();
      await tap(tester, 'Delete and start fresh');
      expect(find.bySemanticsLabel('Start fresh progress'), findsOneWidget);
      expect(find.text('Saving a safety copy to Google Drive…'), findsOneWidget);
      device.drive.gate!.complete();
      device.drive.gate = null;
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.textContaining('Everything was deleted.')),
        isSemantics(isLiveRegion: true),
      );
      handle.dispose();
    });

    testWidgets('progress is shown while deleting, with how far it has got', (tester) async {
      final device = await phone();
      await open(tester, device.store);
      await tap(tester, 'Start fresh');
      await tap(tester, 'I understand this cannot be undone');
      // Hold the run once the safety copy is saved and tidied.
      var copySaved = false;
      device.drive.afterCall = (_, call) {
        if (call.startsWith('upload')) copySaved = true;
        if (copySaved && call.startsWith('list')) device.drive.gate ??= Completer<void>();
      };
      await tap(tester, 'Delete and start fresh');
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Starting fresh'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
      expect(find.textContaining(RegExp(r'Deleting \d+ of \d+|Replacing the backup')), findsOneWidget);
      expect(bar.semanticsLabel, 'Start fresh progress');
      expect(find.text('Go back'), findsNothing, reason: 'no way to start a second run');
      device.drive.afterCall = null;
      device.drive.gate!.complete();
      device.drive.gate = null;
      await tester.pumpAndSettle();
      expect(find.text('All done'), findsOneWidget);
    });

    // BUG: lib/widgets/past_data_sheet.dart:189 (_startFresh) and :16
    // (showPastDataSheet). Expected: closing the sheet while Start fresh
    // is deleting still ends with the person told how it ended. Actual:
    // the sheet can be dismissed mid-run (back, tap outside, drag down);
    // the run goes on unseen and its outcome, a failure included, is
    // never shown.
    for (final how in ['back', 'a tap outside', 'a drag down']) {
      testWidgets('closing the sheet by $how while it deletes still says how it ended',
          (tester) async {
        final device = await phone();
        await app.pumpApp(tester, device.store);
        await device.store.checkForPastData();
        await tester.pumpAndSettle();
        await tap(tester, 'Start fresh');
        await tap(tester, 'I understand this cannot be undone');
        device.drive.gate = Completer<void>();
        await tap(tester, 'Delete and start fresh');
        expect(find.text('Starting fresh'), findsOneWidget);

        switch (how) {
          case 'back':
            await tester.binding.handlePopRoute();
          case 'a tap outside':
            await tester.tapAt(const Offset(206, 12));
          default:
            await tester.drag(find.text('Starting fresh'), const Offset(0, 700), warnIfMissed: false);
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        device.drive.gate!.complete();
        device.drive.gate = null;
        await tester.pumpAndSettle();

        expect(device.store.allMeals, isEmpty, reason: 'the run was not left half done');
        expect(find.textContaining('Everything was deleted.'), findsOneWidget);
        expect(app.takeAllExceptions(tester), isEmpty);
      });
    }

    testWidgets('a confirmation shown for another account deletes nothing', (tester) async {
      final device = await phone();
      const summary = PastDataSummary(
        ownerId: 'someone-else',
        account: PastDataCounts(meals: 2, firstDay: '2026-12-20', lastDay: '2026-12-20'),
        drive: DrivePastData(DriveCheck.none),
      );
      await open(tester, device.store, summary: summary);
      await tap(tester, 'Start fresh');
      await tap(tester, 'I understand this cannot be undone');
      await tap(tester, 'Delete and start fresh');
      await tester.pumpAndSettle();
      expect(find.text('Stopped'), findsOneWidget);
      expect(device.store.allMeals, hasLength(2));
      expect(device.store.savedFoods, hasLength(1));
      expect(
        device.drive.calls.where((c) => c.startsWith('upload') || c.startsWith('delete')),
        isEmpty,
      );
    });

    testWidgets('a run that stops part-way says so and offers to try again', (tester) async {
      final device = await phone();
      await open(tester, device.store);
      await tap(tester, 'Start fresh');
      await tap(tester, 'I understand this cannot be undone');
      var uploads = 0;
      device.drive.afterCall = (_, call) {
        if (call.startsWith('upload') && uploads++ == 0) {
          device.drive.failAlways['upload'] = DriveFailure.offline;
        }
      };
      await tap(tester, 'Delete and start fresh');
      await tester.pumpAndSettle();
      expect(find.text('Stopped'), findsOneWidget);
      expect(find.textContaining('could not be replaced'), findsOneWidget);
      expect(find.textContaining('A safety copy named nutrition-backup-before-reset-'), findsOneWidget);
      device.drive
        ..afterCall = null
        ..failAlways.clear();
      await tap(tester, 'Try again');
      await tester.pumpAndSettle();
      expect(find.text('Start fresh'), findsOneWidget, reason: 'the choice is offered again');
      expect(app.takeAllExceptions(tester), isEmpty);
    });

    testWidgets('"Not now" changes nothing and records no choice', (tester) async {
      final device = await phone();
      final files = Map.of(device.drive.files);
      await app.pumpApp(tester, device.store);
      await device.store.checkForPastData();
      await tester.pumpAndSettle();
      expect(find.text('Past data found'), findsOneWidget);
      await tap(tester, 'Not now');
      await tester.pumpAndSettle();
      expect(find.byType(PastDataSheet), findsNothing);
      expect(device.store.allMeals, hasLength(2));
      expect(device.drive.files, files);
      await device.store.checkForPastData();
      await tester.pumpAndSettle();
      expect(find.text('Past data found'), findsOneWidget, reason: 'asked again');
    });

    testWidgets('Profile opens the same sheet on demand', (tester) async {
      final device = await phone();
      await app.pumpApp(tester, device.store, size: const Size(412, 4400));
      await app.openTab(tester, 'Profile');
      final entry = find.widgetWithText(ListTile, 'Past data in your Google account');
      expect(entry, findsOneWidget);
      expect(tester.getSize(entry).height, greaterThanOrEqualTo(48));
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.text('Past data found'), findsOneWidget);
      expect(find.text('2 meals'), findsOneWidget);
      expect(find.text('3 meals'), findsOneWidget);
    });
  });
}
