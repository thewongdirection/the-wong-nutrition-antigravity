// "Start fresh": the safety copy, the order of the steps, what happens when
// a step fails or the account changes, and running it again.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/backup/account_reset_service.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/past_data_service.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/health/health_record_mapper.dart';
import 'package:the_wong_nutrition/services/health/health_write_service.dart';

import 'past_data_support.dart';
import 'support.dart';

PastDataRig _rig({FakeAccount? account, String? token = 'token-1'}) {
  final rig = PastDataRig(account: account, token: token);
  addTearDown(rig.dispose);
  return rig;
}

const _everyRemoval = [
  'alert owner1_alert_1',
  'meal owner1_meal_1',
  'meal owner1_meal_2',
  'water 2026-12-20',
  'water 2026-12-21',
  'metric owner1_bm_1',
  'food owner1_food_1',
  'profile',
];

bool _holdsNothing(FakeAccount account) =>
    account.meals.isEmpty &&
    account.hydration.isEmpty &&
    account.bodyMetrics.isEmpty &&
    account.savedFoods.isEmpty &&
    account.alerts.isEmpty;

void main() {
  group('a run that completes', () {
    test('saves the copy first, removes every record, then replaces the backup', () async {
      final rig = _rig();
      await rig.backup.setEnabled(true);
      await rig.backup.backUpNow();
      final meals = rig.latestInDrive()!.meals.length;
      expect(meals, 2);

      List<String>? drivesNamesAtFirstRemoval;
      rig.account.beforeErase = (number) {
        if (number == 1) drivesNamesAtFirstRemoval = rig.drive.names;
      };
      final steps = <ResetStep>[];
      final outcome = await rig.reset.startFresh(
        onProgress: (progress) {
          if (steps.isEmpty || steps.last != progress.step) steps.add(progress.step);
        },
      );

      expect(outcome.end, ResetEnd.completed);
      expect(steps, [ResetStep.safetyCopy, ResetStep.deleting, ResetStep.backup]);
      const copyName = 'nutrition-backup-before-reset-20261228T101500Z.json';
      expect(outcome.safetyCopy, SafetyCopyState.saved);
      expect(outcome.safetyCopyName, copyName);
      expect(drivesNamesAtFirstRemoval, contains(copyName), reason: 'the copy comes first');

      expect(rig.account.erased, _everyRemoval);
      expect((outcome.deleted, outcome.total), (8, 8));
      expect(_holdsNothing(rig.account), isTrue);
      expect(rig.account.profile!.updatedAt, isNot(sampleProfile().updatedAt));

      expect(outcome.backup, BackupAfterReset.replaced);
      final latest = rig.latestInDrive()!;
      expect(latest.meals, isEmpty);
      expect(latest.hydration, isEmpty);
      expect(latest.bodyMetrics, isEmpty);
      expect(latest.savedFoods, isEmpty);
      expect(
        latest.deletedKeys,
        containsAll([
          'mealEntries/owner1_meal_1',
          'mealEntries/owner1_meal_2',
          'hydrationLogs/owner1_2026-12-20',
          'bodyMetrics/owner1_bm_1',
          'customFoods/owner1_food_1',
        ]),
      );

      expect(await rig.settings.pastDataChoice(sampleOwner), PastDataChoice.startedFresh.name);
      expect(await rig.settings.resetSafetyCopy(sampleOwner), '');
    });

    test('the safety copy is a readable backup of everything that was there', () async {
      final rig = _rig();
      final outcome = await rig.reset.startFresh();
      final copy = BackupCodec.decode(rig.drive.contentOf(outcome.safetyCopyName!)!).snapshot!;
      expect(copy.meals.map((m) => m.id), ['owner1_meal_1', 'owner1_meal_2']);
      expect(copy.hydration.map((d) => d.waterMl), [750, 0]);
      expect(copy.bodyMetrics.single.id, 'owner1_bm_1');
      expect(copy.savedFoods.single.id, 'owner1_food_1');
      expect(copy.profile, isNotNull);
      expect(copy.deleted, isEmpty, reason: 'written before the removals are recorded');
    });

    test('the copy also holds what only the Drive backup had', () async {
      final rig = _rig(account: FakeAccount(meals: [sampleMeal('1')]));
      rig.putLatest(sampleSnapshot(
        profile: sampleProfile(),
        meals: [sampleMeal('1'), sampleMeal('9')],
        hydration: [sampleWater('2026-12-10', 400)],
        savedFoods: [sampleFood('7')],
      ));
      final outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      final copy = BackupCodec.decode(rig.drive.contentOf(outcome.safetyCopyName!)!).snapshot!;
      expect(copy.meals.map((m) => m.id), unorderedEquals(['owner1_meal_1', 'owner1_meal_9']));
      expect(copy.hydration.single.dateKey, '2026-12-10');
      expect(copy.savedFoods.single.id, 'owner1_food_7');
      expect(copy.profile, isNotNull);
      // Backup is off, but Drive held a backup with those records: replaced.
      expect(outcome.backup, BackupAfterReset.replaced);
      expect(rig.latestInDrive()!.meals, isEmpty);
    });

    test('nothing removed is offered back afterwards, even from an old copy', () async {
      final rig = _rig();
      final before = sampleSnapshot(
        meals: rig.account.meals,
        hydration: rig.account.hydration,
        bodyMetrics: rig.account.bodyMetrics,
        savedFoods: rig.account.savedFoods,
      );
      await rig.reset.startFresh();
      // The latest is lost; only an older dated copy with the old records is left.
      rig.drive.files.remove(rig.drive.idOf(DriveBackupFile.latestName));
      rig.drive.put('nutrition-backup-2026-12-20.json', BackupCodec.encode(before));
      final offer = await rig.restore.findOffer();
      // Only the profile in that copy... there is none, so nothing at all.
      expect(offer.kind, RestoreOfferKind.upToDate);
      final summary = await rig.pastData.look();
      expect(summary!.hasPastData, isFalse);
    });

    test('with backup off and no backup in Drive, none is created', () async {
      final rig = _rig();
      final outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.backup, BackupAfterReset.notNeeded);
      expect(rig.drive.names, [outcome.safetyCopyName]);
    });

    test('an empty account with nothing in Drive saves no copy and completes', () async {
      final rig = _rig(account: FakeAccount());
      final outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.safetyCopy, SafetyCopyState.nothingToSave);
      expect(outcome.total, 0);
      expect(rig.drive.names, isEmpty);
    });

    test('running it again after it completed removes nothing more', () async {
      final rig = _rig();
      await rig.backup.setEnabled(true);
      await rig.reset.startFresh();
      rig.account.erased.clear();
      rig.clock.now = rig.clock.now.add(const Duration(minutes: 1));
      final again = await rig.reset.startFresh();
      expect(again.end, ResetEnd.completed);
      // Only the profile is there, already at its defaults.
      expect(rig.account.erased, ['profile']);
      expect(rig.latestInDrive()!.meals, isEmpty);
    });
  });

  group('safety copies in Drive', () {
    test('the newest three are kept; dated copies and the latest are left alone', () async {
      final rig = _rig();
      // Earlier safety copies of this account: only those are ever removed.
      final earlier = BackupCodec.encode(sampleSnapshot(meals: [sampleMeal('9')]));
      for (final stamp in ['20261201T000000Z', '20261202T000000Z', '20261203T000000Z']) {
        rig.drive.put('nutrition-backup-before-reset-$stamp.json', earlier);
      }
      rig.drive.put('nutrition-backup-2026-12-01.json', '{}');
      final outcome = await rig.reset.startFresh();
      expect(rig.safetyCopies, [
        'nutrition-backup-before-reset-20261202T000000Z.json',
        'nutrition-backup-before-reset-20261203T000000Z.json',
        outcome.safetyCopyName,
      ]);
      expect(rig.drive.names, contains('nutrition-backup-2026-12-01.json'));
    });

    test('a backup run never removes them or counts them as dated copies', () async {
      final rig = _rig();
      for (var day = 1; day <= 9; day++) {
        rig.drive.put('nutrition-backup-2026-12-0$day.json', '{}');
      }
      for (var n = 1; n <= 3; n++) {
        rig.drive.put('nutrition-backup-before-reset-2026120${n}T000000Z.json', '{}');
      }
      await rig.backup.setEnabled(true);
      expect(await rig.backup.backUpNow(), isTrue);
      expect(rig.safetyCopies, hasLength(3));
      final dated = rig.drive.names.where((n) => RegExp(r'-\d{4}-\d{2}-\d{2}\.json$').hasMatch(n));
      expect(dated, hasLength(7));
    });

    test('they are never read as a backup or offered by the check after sign-in', () async {
      final rig = _rig(account: FakeAccount());
      rig.drive.put(
        'nutrition-backup-before-reset-20261201T000000Z.json',
        BackupCodec.encode(sampleSnapshot(meals: [sampleMeal('1')])),
      );
      expect((await rig.restore.findOffer()).kind, RestoreOfferKind.noBackup);
      expect(await rig.pastData.checkAfterSignIn(), PastDataSignInCheck.nothingFound);
      await rig.restore.checkAfterSignIn();
      expect(rig.restore.pendingOffer.value, isNull);
      expect(rig.drive.calls.where((call) => call.startsWith('download')), isEmpty);
    });
  });

  group('when no safety copy can be saved', () {
    Future<void> expectUntouched(PastDataRig rig) async {
      expect(rig.account.erased, isEmpty);
      expect(rig.account.meals, hasLength(2));
      expect(await rig.tombstones.known(sampleOwner), isEmpty);
      expect(await rig.settings.pastDataChoice(sampleOwner), '');
      expect(rig.safetyCopies, isEmpty);
    }

    test('Drive not connected: it stops before deleting anything', () async {
      final rig = _rig(token: null);
      final outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.safetyCopyNeeded);
      expect(outcome.safetyCopyProblem, SafetyCopyProblem.notConnected);
      expect(rig.drive.calls, isEmpty);
      await expectUntouched(rig);
    });

    for (final verb in ['folder', 'list', 'download', 'upload']) {
      test('Drive fails at "$verb": it stops before deleting anything', () async {
        final rig = _rig();
        rig.putLatest(sampleSnapshot(meals: [sampleMeal('1')]));
        if (verb == 'folder') rig.drive.folderId = 'folder1';
        rig.drive.failNext[verb] = DriveFailure.offline;
        if (verb == 'folder') rig.session.forgetFolder();
        final outcome = await rig.reset.startFresh();
        expect(outcome.end, ResetEnd.safetyCopyNeeded, reason: verb);
        expect(outcome.safetyCopyProblem, SafetyCopyProblem.drive);
        expect(outcome.driveFailure, DriveFailure.offline);
        await expectUntouched(rig);
      });
    }

    test('a refused token counts as not connected', () async {
      final rig = _rig();
      rig.drive.failNext['upload'] = DriveFailure.unauthorized;
      final outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.safetyCopyNeeded);
      expect(outcome.safetyCopyProblem, SafetyCopyProblem.notConnected);
      await expectUntouched(rig);
    });

    test('"Delete without a safety copy" goes ahead and says the backup was not replaced',
        () async {
      final rig = _rig(token: null);
      final outcome = await rig.reset.startFresh(withoutSafetyCopy: true);
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.safetyCopy, SafetyCopyState.none);
      expect(outcome.backup, BackupAfterReset.notReplaced);
      expect(rig.account.erased, _everyRemoval);
      expect(rig.drive.calls, isEmpty);
      expect(await rig.settings.pastDataChoice(sampleOwner), PastDataChoice.startedFresh.name);
    });
  });

  group('interruptions and failures', () {
    test('records still loading: nothing is changed', () async {
      final rig = _rig()..account.hasAllRecords = false;
      final outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.notLoaded);
      expect(rig.account.erased, isEmpty);
      expect(rig.drive.calls, isEmpty);
    });

    test('nobody signed in: nothing is changed', () async {
      final rig = _rig()..signInAs(null);
      expect((await rig.reset.startFresh()).end, ResetEnd.cancelled);
      expect(rig.account.erased, isEmpty);
    });

    for (var failAt = 1; failAt <= _everyRemoval.length; failAt++) {
      test('removal $failAt fails: it says how far it got, and a second run finishes', () async {
        final rig = _rig();
        await rig.backup.setEnabled(true);
        rig.account.failOnErase = failAt;
        final first = await rig.reset.startFresh();
        expect(first.end, ResetEnd.failed);
        expect(first.failedStep, ResetStep.deleting);
        expect((first.deleted, first.total), (failAt - 1, 8));
        expect(rig.account.erased, _everyRemoval.take(failAt - 1));
        expect(await rig.settings.pastDataChoice(sampleOwner), '');
        expect(await rig.settings.resetSafetyCopy(sampleOwner), first.safetyCopyName);
        expect(rig.drive.idOf(DriveBackupFile.latestName), isNull, reason: 'not replaced yet');

        rig.clock.now = rig.clock.now.add(const Duration(minutes: 5));
        final second = await rig.reset.startFresh();
        expect(second.end, ResetEnd.completed);
        expect(rig.account.erased, _everyRemoval, reason: 'each record removed exactly once');
        expect(_holdsNothing(rig.account), isTrue);
        expect(rig.latestInDrive()!.meals, isEmpty);
        expect(rig.safetyCopies, contains(first.safetyCopyName), reason: 'the full copy is kept');
        expect(await rig.settings.pastDataChoice(sampleOwner), PastDataChoice.startedFresh.name);
      });
    }

    test('the first, full copy outlives any number of interrupted runs', () async {
      final rig = _rig(account: FakeAccount(meals: [for (var i = 1; i <= 6; i++) sampleMeal('$i')]));
      String? firstCopy;
      for (var run = 1; run <= 5; run++) {
        rig.account.failOnErase = rig.account.erased.length + 1;
        final outcome = await rig.reset.startFresh();
        expect(outcome.end, ResetEnd.failed);
        firstCopy ??= outcome.safetyCopyName;
        rig.clock.now = rig.clock.now.add(const Duration(minutes: 1));
      }
      expect(rig.safetyCopies, contains(firstCopy));
      expect(rig.safetyCopies, hasLength(AccountResetService.safetyCopiesKept + 1));
      final copy = BackupCodec.decode(rig.drive.contentOf(firstCopy!)!).snapshot!;
      expect(copy.meals, hasLength(6));
    });

    test('sign-out during the removals stops at once and writes nothing more', () async {
      final rig = _rig();
      await rig.backup.setEnabled(true);
      rig.account.beforeErase = (number) {
        if (number == 4) rig.signInAs(null);
      };
      final outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.cancelled);
      expect(rig.account.erased, _everyRemoval.take(3));
      expect(rig.drive.idOf(DriveBackupFile.latestName), isNull);
      expect(await rig.settings.pastDataChoice(sampleOwner), '');
    });

    test('a switch to another account stops it; the new account is not touched', () async {
      final rig = _rig();
      final callsBefore = <String>[];
      rig.account.beforeErase = (number) {
        if (number == 3) {
          rig.signInAs('owner2', token: 'token-b');
          callsBefore.addAll(rig.drive.calls);
        }
      };
      final outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.cancelled);
      // The removal under way when the account changed is the last one.
      expect(rig.account.erased, _everyRemoval.take(3));
      expect(rig.drive.calls, callsBefore, reason: 'no Drive call after the switch');
      expect(rig.drive.tokens, isNot(contains('token-b')));
      expect(await rig.settings.pastDataChoice('owner2'), '');
      expect(await rig.tombstones.known('owner2'), isEmpty);
    });

    test('sign-out while the safety copy is being saved deletes nothing', () async {
      final rig = _rig();
      rig.drive.gate = Completer<void>();
      final run = rig.reset.startFresh();
      await pumpEventQueue();
      rig.signInAs(null);
      rig.drive.gate!.complete();
      final outcome = await run;
      expect(outcome.end, ResetEnd.cancelled);
      expect(rig.account.erased, isEmpty);
      expect(rig.account.meals, hasLength(2));
      expect(rig.safetyCopies, isEmpty);
    });

    test('sign-out while the backup is being replaced records no choice', () async {
      final rig = _rig();
      await rig.backup.setEnabled(true);
      rig.account.beforeErase = (number) {
        if (number == 8) rig.drive.gate = Completer<void>();
      };
      final run = rig.reset.startFresh();
      await pumpEventQueue();
      rig.signInAs(null);
      rig.drive.gate!.complete();
      final outcome = await run;
      expect(outcome.end, ResetEnd.cancelled);
      expect(await rig.settings.pastDataChoice(sampleOwner), '');
      expect(rig.drive.idOf(DriveBackupFile.latestName), isNull);
    });

    test('the backup cannot be replaced: it says so, and a second run finishes', () async {
      final drive = _RefusingDrive();
      final rig = PastDataRig(drive: drive);
      addTearDown(rig.dispose);
      await rig.backup.setEnabled(true);
      await rig.backup.backUpNow();
      rig.account.beforeErase = (number) {
        if (number == 8) drive.refuseBackups = true;
      };
      var outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.failed);
      expect(outcome.failedStep, ResetStep.backup);
      expect(_holdsNothing(rig.account), isTrue);
      expect(rig.latestInDrive()!.meals, hasLength(2), reason: 'the old backup is still there');
      expect(await rig.settings.pastDataChoice(sampleOwner), '');

      rig.account.beforeErase = null;
      drive.refuseBackups = false;
      rig.clock.now = rig.clock.now.add(const Duration(minutes: 1));
      outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.backup, BackupAfterReset.replaced);
      expect(rig.latestInDrive()!.meals, isEmpty);
    });

    test('records that never leave the store stop the backup from being replaced', () async {
      final rig = _rig(account: _StickyAccount());
      await rig.backup.setEnabled(true);
      final outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.failed);
      expect(outcome.failedStep, ResetStep.backup);
      expect(rig.waits, 50);
      expect(rig.drive.idOf(DriveBackupFile.latestName), isNull);
    });
  });

  group('Health Connect', () {
    test('with the switch on, each meal and day of water is removed there too', () async {
      final rig = _rig();
      await rig.healthWrite.enable();
      final outcome = await rig.reset.startFresh();
      expect(outcome.health, HealthCleanup.removed);
      expect(
        rig.health.calls,
        containsAll([
          'deleteMeal ${HealthRecordMapper.mealRecordId('owner1_meal_1')}',
          'deleteMeal ${HealthRecordMapper.mealRecordId('owner1_meal_2')}',
          'deleteHydration ${HealthRecordMapper.hydrationRecordId('2026-12-20')}',
          'deleteHydration ${HealthRecordMapper.hydrationRecordId('2026-12-21')}',
        ]),
      );
      expect(rig.health.calls.where((call) => call.startsWith('write')), isEmpty);
    });

    test('with the switch off, Health Connect is not touched', () async {
      final rig = _rig();
      final outcome = await rig.reset.startFresh();
      expect(outcome.health, HealthCleanup.off);
      expect(rig.health.calls, isEmpty);
    });

    test('a Health Connect that fails is reported and does not stop the reset', () async {
      final rig = _rig();
      await rig.healthWrite.enable();
      rig.health.throwOnWrite = true;
      final outcome = await rig.reset.startFresh();
      expect(outcome.end, ResetEnd.completed);
      expect(outcome.health, HealthCleanup.incomplete);
      expect(rig.healthWrite.state.value, HealthWriteState.onWithProblem);
      expect(_holdsNothing(rig.account), isTrue);
    });

    test('a record whose removal failed is not removed from Health Connect', () async {
      final rig = _rig();
      await rig.healthWrite.enable();
      rig.account.failOnErase = 2;
      await rig.reset.startFresh();
      expect(rig.health.calls, isEmpty);
    });
  });
}

/// An account whose meals stay in its list after being removed, like a
/// store that has not heard back from the cloud.
class _StickyAccount extends FakeAccount {
  _StickyAccount() : super(meals: [sampleMeal('1')]);

  @override
  Future<void> eraseMeal(String id) async => erased.add('meal $id');
}

/// A Drive that can be made to refuse every write of the latest backup.
class _RefusingDrive extends FakeDrive {
  bool refuseBackups = false;

  @override
  Future<DriveResult<DriveBackupFile>> upload(
    String token, {
    required String folderId,
    required String name,
    required String content,
    String? existingFileId,
  }) async {
    if (refuseBackups && name == DriveBackupFile.latestName) {
      return const DriveResult.failed(DriveFailure.server);
    }
    return super.upload(
      token,
      folderId: folderId,
      name: name,
      content: content,
      existingFileId: existingFileId,
    );
  }
}
