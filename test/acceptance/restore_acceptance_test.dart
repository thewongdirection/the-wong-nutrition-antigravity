// Requirement C: "When logged in, it should check for any existing records
// and offer to restore old data". Sample data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/account_notice.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_data_source.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';

import 'support.dart';

/// A fresh device whose Drive holds [backup] as the latest file.
Device _deviceWith(BackupSnapshot backup, {FakeSource? account}) {
  final device = Device(source: account ?? FakeSource());
  device.drive.put(latestFile, BackupCodec.encode(backup));
  device.drive.restart();
  return device;
}

String _dated(String day) => 'nutrition-backup-$day.json';

void main() {
  group('the notice after sign-in', () {
    test('says how many meals and from when', () {
      final text = AccountNotice.describe(AccountRecords(
        meals: [
          sampleMeal('1', dateKey: '2026-11-03'),
          sampleMeal('2', dateKey: '2026-12-24'),
          sampleMeal('3', dateKey: '2026-12-01'),
        ],
      ));
      expect(text, 'Loaded 3 meals from 3 Nov to 24 Dec from your account');
    });

    test('one meal, one day', () {
      final text = AccountNotice.describe(AccountRecords(meals: [sampleMeal('1')]));
      expect(text, 'Loaded 1 meal from 20 Dec from your account');
    });

    test('across a year end the years are said', () {
      final text = AccountNotice.describe(AccountRecords(
        meals: [
          sampleMeal('1', dateKey: '2026-12-31'),
          sampleMeal('2', dateKey: '2027-01-01'),
        ],
      ));
      expect(text, 'Loaded 2 meals from 31 Dec 2026 to 1 Jan 2027 from your account');
    });

    test('29 Feb reads as 29 Feb, whatever the device time zone', () {
      final text = AccountNotice.describe(AccountRecords(
        meals: [sampleMeal('1', dateKey: '2028-02-29')],
      ));
      expect(text, 'Loaded 1 meal from 29 Feb from your account');
    });

    test('an empty account gets no notice; other records are counted', () {
      expect(AccountNotice.describe(const AccountRecords()), isNull);
      expect(
        AccountNotice.describe(AccountRecords(
          hydration: [sampleWater('2026-12-20', 500)],
          savedFoods: [sampleFood('1')],
        )),
        'Loaded 2 records from your account',
      );
    });

    test('the notice never holds what was eaten, weights or the email', () {
      final text = AccountNotice.describe(AccountRecords(
        profile: sampleProfile().copyWith(email: fakeEmail, displayName: 'Sample Person'),
        meals: [sampleMeal('1', calories: 987)],
        bodyMetrics: [sampleMetric('1', weightKg: 71.5)],
      ))!;
      for (final secret in ['987', '71.5', fakeEmail, 'Sample Person', 'Chicken Rice']) {
        expect(text.contains(secret), isFalse, reason: secret);
      }
    });
  });

  group('the check after sign-in', () {
    test('offers a backup that has records the account lacks, once', () async {
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('2')]));
      var offers = 0;
      device.restore.pendingOffer.addListener(() {
        if (device.restore.pendingOffer.value != null) offers++;
      });
      await device.restore.checkAfterSignIn();
      final offer = device.restore.pendingOffer.value!;
      expect(offers, 1);
      expect(offer.kind, RestoreOfferKind.available);
      expect(offer.plan!.meals, hasLength(2));
      expect(device.source.writes, isEmpty, reason: 'an offer writes nothing');
      expect(device.drive.calls.any((c) => c.startsWith('upload') || c.startsWith('delete')),
          isFalse);
      expect(device.drive.calls, isNot(contains('folder create')));
    });

    test('is quiet when the account already has everything', () async {
      final device = _deviceWith(
        sampleSnapshot(meals: [sampleMeal('1')]),
        account: FakeSource(meals: [sampleMeal('1')]),
      );
      await device.restore.checkAfterSignIn();
      expect(device.restore.pendingOffer.value, isNull);
    });

    test('is quiet with no backup, no token, or no account, and never prompts', () async {
      final none = Device();
      await none.restore.checkAfterSignIn();
      expect(none.restore.pendingOffer.value, isNull);

      final noToken = Device(token: null);
      noToken.drive.put(latestFile, BackupCodec.encode(sampleSnapshot(meals: [sampleMeal('1')])));
      noToken.drive.restart();
      await noToken.restore.checkAfterSignIn();
      expect(noToken.restore.pendingOffer.value, isNull);
      expect(noToken.drive.calls, isEmpty);
      expect(noToken.auth.reconnects, 0);

      final signedOut = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]))..signOut();
      await signedOut.restore.checkAfterSignIn();
      expect(signedOut.restore.pendingOffer.value, isNull);
      expect(signedOut.drive.calls, isEmpty);
    });

    for (final failure in DriveFailure.values) {
      test('is quiet, and does not throw, when Drive answers ${failure.name}', () async {
        for (var at = 0; at < 3; at++) {
          final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
          device.drive.failAt[at] = failure;
          try {
            await device.restore.checkAfterSignIn();
          } catch (error) {
            fail('threw $error');
          }
          expect(device.restore.pendingOffer.value, isNull, reason: 'call ${at + 1}');
          expect(device.auth.reconnects, 0);
          expect(device.source.writes, isEmpty);
        }
      });
    }

    for (var at = 0; at < 3; at++) {
      test('signing out after call ${at + 1} of the check leaves no offer behind', () async {
        final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
        device.drive.afterCall = (index, call) {
          if (index == at) device.signOut();
        };
        await device.restore.checkAfterSignIn();
        expect(device.restore.pendingOffer.value, isNull);
        expect(device.drive.calls, hasLength(at + 1));
      });

      test('switching account after call ${at + 1} of the check: the look stops there and '
          'leaves no offer for the new account', () async {
        final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
        device.drive.afterCall = (index, call) {
          if (index == at) device.signInAs('owner2', token: fakeTokenB);
        };
        await device.restore.checkAfterSignIn();
        expect(device.restore.pendingOffer.value, isNull);
        expect(await device.settings.dismissedRestoreChecksum('owner2'), '');
        // BUG: lib/services/backup/restore_service.dart:156-201. Unlike a
        // backup run, _findOffer does not check the account after each
        // wait. Expected: once the account has changed, the look that was
        // started for the first account asks Drive for nothing more.
        // Actual: it goes on to list and download the first account's
        // folder and files using the new account's token (the answer is
        // then thrown away, so nothing is shown or written).
        expect(device.drive.tokens.contains(fakeTokenB), isFalse);
        expect(device.drive.calls, hasLength(at + 1));
      });
    }

    test('switching account while the "Not now" answer is being read leaves no offer',
        () async {
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
      device.store.afterRead = (key) {
        if (key == DeviceSettings.dismissedRestoreKey) device.signInAs('owner2', token: fakeTokenB);
      };
      await device.restore.checkAfterSignIn();
      expect(device.restore.pendingOffer.value, isNull);
    });

    test('an offer waiting to be shown is withdrawn when the account changes', () async {
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
      await device.restore.checkAfterSignIn();
      expect(device.restore.pendingOffer.value, isNotNull);
      device.signInAs('owner2', token: fakeTokenB);
      expect(device.restore.pendingOffer.value, isNull);
    });
  });

  group('"Not now"', () {
    test('is remembered for that backup, across a restart', () async {
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
      await device.restore.checkAfterSignIn();
      await device.restore.dismiss(device.restore.pendingOffer.value!);
      device.restore.clearPendingOffer();

      await device.restore.checkAfterSignIn();
      expect(device.restore.pendingOffer.value, isNull);

      final restarted = Device(drive: device.drive, store: device.store);
      await restarted.restore.checkAfterSignIn();
      expect(restarted.restore.pendingOffer.value, isNull);
    });

    test('the Profile button still finds the backup after "Not now"', () async {
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
      final offer = await device.restore.findOffer();
      await device.restore.dismiss(offer);
      final again = await device.restore.findOffer();
      expect(again.kind, RestoreOfferKind.available);
    });

    test('a changed backup is offered again; the same one, re-uploaded, is not', () async {
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
      await device.restore.checkAfterSignIn();
      await device.restore.dismiss(device.restore.pendingOffer.value!);
      device.restore.clearPendingOffer();

      // The very same bytes under a new file id.
      final same = device.drive.contentOf(latestFile)!;
      device.drive.files.clear();
      device.drive.put(latestFile, same);
      await device.restore.checkAfterSignIn();
      expect(device.restore.pendingOffer.value, isNull);

      device.drive.files.clear();
      device.drive.put(
        latestFile,
        BackupCodec.encode(sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('2')])),
      );
      await device.restore.checkAfterSignIn();
      expect(device.restore.pendingOffer.value, isNotNull);
    });

    test('one account\'s "Not now" does not hide another account\'s offer', () async {
      final backup = sampleSnapshot(
        meals: [sampleMeal('1'), sampleMeal('1', owner: 'owner2')],
      );
      final device = _deviceWith(backup);
      await device.restore.checkAfterSignIn();
      await device.restore.dismiss(device.restore.pendingOffer.value!);

      device.signInAs('owner2', token: fakeTokenB);
      await device.restore.checkAfterSignIn();
      final offer = device.restore.pendingOffer.value;
      expect(offer, isNotNull, reason: 'the same checksum, another account');
      expect(sortedIds(offer!.plan!.meals), ['owner2_meal_1']);
    });

    test('each account\'s "Not now" is kept when the other account also answers', () async {
      final backup = sampleSnapshot(
        meals: [sampleMeal('1'), sampleMeal('1', owner: 'owner2')],
      );
      final device = _deviceWith(backup);
      await device.restore.checkAfterSignIn();
      await device.restore.dismiss(device.restore.pendingOffer.value!);

      device.signInAs('owner2', token: fakeTokenB);
      await device.restore.checkAfterSignIn();
      await device.restore.dismiss(device.restore.pendingOffer.value!);

      device.signInAs(sampleOwner, token: fakeToken);
      await device.restore.checkAfterSignIn();
      // BUG: lib/services/device_settings.dart:44-45 and :84-85. The
      // answer is kept in one slot ({owner, value}) for the whole device,
      // so the second account's answer replaces the first account's.
      // Expected: "Not now" is remembered per account until that account's
      // backup changes. Actual: after another account answers on the same
      // phone, the first account is asked again about the same backup.
      expect(device.restore.pendingOffer.value, isNull);
    });

    test('"Not now" pressed after the account changed is not saved for the new account',
        () async {
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
      final offerForFirst = await device.restore.findOffer();
      device.signInAs('owner2', token: fakeTokenB);
      await device.restore.dismiss(offerForFirst);
      // BUG: lib/services/backup/restore_service.dart:125-130. dismiss()
      // saves under whoever is signed in now (`source.ownerId`) instead of
      // the account the offer was found for (`offer.ownerId`).
      // Expected: nothing is saved for the second account. Actual: the
      // first account's backup checksum is stored as the second account's
      // "Not now" answer.
      expect(await device.settings.dismissedRestoreChecksum('owner2'), '');
    });

    test('"Not now" after signing out saves nothing and does not throw', () async {
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
      final offer = await device.restore.findOffer();
      device.signOut();
      await device.restore.dismiss(offer);
      expect(device.store.values.containsKey(DeviceSettings.dismissedRestoreKey), isFalse);
    });
  });

  group('restoring', () {
    test('nothing: an empty backup is "up to date" and restores nothing', () async {
      final device = _deviceWith(sampleSnapshot());
      final offer = await device.restore.findOffer();
      expect(offer.kind, RestoreOfferKind.upToDate);
      final outcome = await device.restore.restore(offer);
      expect(outcome.end, RestoreEnd.completed);
      expect(outcome.written, 0);
      expect(device.source.writes, isEmpty);
    });

    test('one record', () async {
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
      final offer = await device.restore.findOffer();
      expect(offer.plan!.total, 1);
      final progress = <String>[];
      final outcome = await device.restore.restore(
        offer,
        onProgress: (written, total) => progress.add('$written/$total'),
      );
      expect(outcome.end, RestoreEnd.completed);
      expect(outcome.written, 1);
      expect(progress, ['1/1']);
      expect(sortedIds(device.source.meals), ['owner1_meal_1']);
    });

    test('2,000 records, each once, with honest progress; a second run writes nothing',
        () async {
      final meals = manyMeals(2000);
      final device = _deviceWith(sampleSnapshot(meals: meals));
      final offer = await device.restore.findOffer();
      expect(offer.plan!.total, 2000);
      final progress = <int>[];
      final outcome = await device.restore.restore(
        offer,
        onProgress: (written, total) {
          expect(total, 2000);
          progress.add(written);
        },
      );
      expect(outcome.end, RestoreEnd.completed);
      expect(outcome.written, 2000);
      expect(progress, [for (var i = 1; i <= 2000; i++) i]);
      expect(device.source.meals, hasLength(2000));
      expect(sortedIds(device.source.meals), sortedIds(meals));
      expect(device.source.writes.toSet(), hasLength(2000));

      // The same offer again, and a fresh look: nothing more to write.
      final second = await device.restore.restore(offer);
      expect(second.end, RestoreEnd.completed);
      expect(second.written, 0);
      expect(device.source.writes, hasLength(2000));
      expect((await device.restore.findOffer()).kind, RestoreOfferKind.upToDate);
    });

    test('stopped by a failed write half-way, then run again: every record exactly once',
        () async {
      final meals = manyMeals(2000);
      final device = _deviceWith(sampleSnapshot(meals: meals));
      final offer = await device.restore.findOffer();
      device.source.failOnWrite = 1001;
      final first = await device.restore.restore(offer);
      expect(first.end, RestoreEnd.failed);
      expect(first.written, 1000);
      expect(first.total, 2000);
      expect(device.source.meals, hasLength(1000));

      final second = await device.restore.restore(offer);
      expect(second.end, RestoreEnd.completed);
      expect(second.written, 1000);
      expect(device.source.meals, hasLength(2000));
      expect(sortedIds(device.source.meals), sortedIds(meals));
      expect(device.source.writes.toSet(), hasLength(2000), reason: 'no record written twice');
    });

    test('a failure on the first and on the last record', () async {
      for (final failAt in [1, 5]) {
        final device = _deviceWith(sampleSnapshot(
          profile: sampleProfile(),
          meals: [sampleMeal('1'), sampleMeal('2')],
          hydration: [sampleWater('2026-12-20', 500)],
          savedFoods: [sampleFood('1')],
        ));
        final offer = await device.restore.findOffer();
        device.source.failOnWrite = failAt;
        final first = await device.restore.restore(offer);
        expect(first.end, RestoreEnd.failed);
        expect(first.written, failAt - 1);
        final second = await device.restore.restore(offer);
        expect(second.end, RestoreEnd.completed);
        expect(first.written + second.written, 5);
        expect(device.source.writes.toSet(), hasLength(5));
      }
    });

    for (final at in [1, 2, 500, 1999, 2000]) {
      test('signing out during write $at of 2,000 stops it there', () async {
        final device = _deviceWith(sampleSnapshot(meals: manyMeals(2000)));
        final offer = await device.restore.findOffer();
        device.source.beforeWrite = (number) {
          if (number == at) device.signOut();
        };
        final outcome = await device.restore.restore(offer);
        expect(outcome.end, RestoreEnd.cancelled);
        expect(outcome.written, at - 1);
        expect(device.source.writes, hasLength(at - 1));
      });

      test('switching account during write $at of 2,000 writes nothing into the new account',
          () async {
        final device = _deviceWith(sampleSnapshot(meals: manyMeals(2000)));
        final offer = await device.restore.findOffer();
        device.source.beforeWrite = (number) {
          if (number == at) device.signInAs('owner2', token: fakeTokenB);
        };
        final outcome = await device.restore.restore(offer);
        // Write number `at` was already on its way to the first account;
        // when it was the last one there is nothing left to cancel.
        expect(outcome.end, at == 2000 ? RestoreEnd.completed : RestoreEnd.cancelled);
        expect(device.source.writes, hasLength(at));
        expect(outcome.written, lessThanOrEqualTo(at));
      });
    }

    test('signing out between the offer and the tap restores nothing', () async {
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]));
      final offer = await device.restore.findOffer();
      device.signOut();
      final outcome = await device.restore.restore(offer);
      expect(outcome.end, RestoreEnd.cancelled);
      expect(device.source.writes, isEmpty);
    });

    test('an offer found for one account is never written into another', () async {
      final device = _deviceWith(sampleSnapshot(
        profile: sampleProfile(),
        meals: [sampleMeal('1')],
        hydration: [sampleWater('2026-12-20', 500)],
      ));
      final offer = await device.restore.findOffer();
      device.signInAs('owner2', token: fakeTokenB);
      final outcome = await device.restore.restore(offer);
      expect(outcome.end, RestoreEnd.cancelled);
      expect(device.source.writes, isEmpty);
      // Even signing back in as the first account needs a fresh look.
      device.signInAs(sampleOwner, token: fakeToken);
      expect(device.source.writes, isEmpty);
    });

    test('signing out while the pending deletions are being read restores nothing', () async {
      final first = _deviceWith(sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('2')]));
      final offer = await first.restore.findOffer();
      expect(offer.kind, RestoreOfferKind.available);
      // The app restarted since: the deletions are read from storage again.
      final device = Device(drive: first.drive, store: first.store, source: first.source);
      device.store.afterRead = (key) {
        if (key == DeviceSettings.tombstonesKey) device.signOut();
      };
      final outcome = await device.restore.restore(offer);
      expect(outcome.end, RestoreEnd.cancelled);
      expect(device.source.writes, isEmpty);
    });

    test('records that arrived since the offer was made are not written again', () async {
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1'), sampleMeal('2')]));
      final offer = await device.restore.findOffer();
      // The cloud sync delivers one of them before the person taps Restore.
      device.source.meals.add(sampleMeal('1'));
      final outcome = await device.restore.restore(offer);
      expect(outcome.written, 1);
      expect(sortedIds(device.source.meals), ['owner1_meal_1', 'owner1_meal_2']);
    });

    test('two restores started together (a double tap) leave each record once', () async {
      final device = _deviceWith(sampleSnapshot(meals: manyMeals(50)));
      final offer = await device.restore.findOffer();
      final both = await Future.wait([
        device.restore.restore(offer),
        device.restore.restore(offer),
      ]);
      expect(device.source.meals, hasLength(50));
      expect(both.every((o) => o.end == RestoreEnd.completed), isTrue);
      expect(sortedIds(device.source.meals).toSet(), hasLength(50));
    });
  });

  group('what a restore may and may not change', () {
    test('a meal the account already has is left exactly as it is', () async {
      final mine = sampleMeal('1', calories: 640);
      final device = _deviceWith(
        sampleSnapshot(meals: [sampleMeal('1', calories: 111), sampleMeal('2')]),
        account: FakeSource(meals: [mine]),
      );
      final offer = await device.restore.findOffer();
      await device.restore.restore(offer);
      expect(device.source.meals.firstWhere((m) => m.id == mine.id).calories, 640);
      expect(device.source.writes, ['meal owner1_meal_2']);
    });

    test('water, body metrics and the profile: the newer copy stays or wins', () async {
      const older = '2026-12-20T05:00:00.000Z';
      const newer = '2026-12-22T05:00:00.000Z';
      final device = _deviceWith(
        sampleSnapshot(
          profile: sampleProfile(updatedAt: older).copyWith(dailyCalorieGoal: 1500),
          hydration: [
            sampleWater('2026-12-20', 250, updatedAt: older), // account is newer
            sampleWater('2026-12-21', 2000, updatedAt: newer), // backup is newer
            sampleWater('2026-12-22', 900, updatedAt: newer), // same time
            sampleWater('2026-12-23', 400, updatedAt: ''), // unreadable
            sampleWater('2026-12-24', 0, updatedAt: newer), // nothing to add
          ],
          bodyMetrics: [
            sampleMetric('old', recordedAt: older, weightKg: 80),
            sampleMetric('new', recordedAt: newer, weightKg: 81),
          ],
        ),
        account: FakeSource(
          profile: sampleProfile(updatedAt: newer).copyWith(dailyCalorieGoal: 2100),
          hydration: [
            sampleWater('2026-12-20', 1000, updatedAt: newer),
            sampleWater('2026-12-21', 500, updatedAt: older),
            sampleWater('2026-12-22', 1200, updatedAt: newer),
            sampleWater('2026-12-23', 600, updatedAt: older),
          ],
          bodyMetrics: [
            sampleMetric('old', recordedAt: newer, weightKg: 70),
            sampleMetric('new', recordedAt: older, weightKg: 71),
          ],
        ),
      );
      final offer = await device.restore.findOffer();
      await device.restore.restore(offer);
      final water = {for (final d in device.source.hydration) d.dateKey: d.waterMl};
      expect(water, {
        '2026-12-20': 1000,
        '2026-12-21': 2000,
        '2026-12-22': 1200,
        '2026-12-23': 600,
      });
      final weights = {for (final m in device.source.bodyMetrics) m.id: m.weightKg};
      expect(weights, {'owner1_bm_old': 70, 'owner1_bm_new': 81});
      expect(device.source.profile!.dailyCalorieGoal, 2100);
    });

    test('times in different zones are compared as instants', () async {
      // 23 Dec 23:30 at UTC-10 is later than 24 Dec 12:00 at UTC+8.
      final device = _deviceWith(
        sampleSnapshot(hydration: [
          sampleWater('2026-12-23', 2000, updatedAt: '2026-12-23T23:30:00.000-10:00'),
        ]),
        account: FakeSource(hydration: [
          sampleWater('2026-12-23', 500, updatedAt: '2026-12-24T12:00:00.000+08:00'),
        ]),
      );
      await device.restore.restore(await device.restore.findOffer());
      expect(device.source.hydration.single.waterMl, 2000);

      final other = _deviceWith(
        sampleSnapshot(hydration: [
          sampleWater('2026-12-23', 2000, updatedAt: '2026-12-24T12:00:00.000+08:00'),
        ]),
        account: FakeSource(hydration: [
          sampleWater('2026-12-23', 500, updatedAt: '2026-12-23T23:30:00.000-10:00'),
        ]),
      );
      await other.restore.restore(await other.restore.findOffer());
      expect(other.source.hydration.single.waterMl, 500);
    });

    test('a restore never removes or empties anything in the account', () async {
      final account = FakeSource(
        profile: sampleProfile(),
        meals: [sampleMeal('mine')],
        hydration: [sampleWater('2026-12-20', 500)],
        bodyMetrics: [sampleMetric('mine')],
        savedFoods: [sampleFood('mine')],
      );
      final device = _deviceWith(sampleSnapshot(meals: [sampleMeal('1')]), account: account);
      await device.restore.restore(await device.restore.findOffer());
      expect(sortedIds(device.source.meals), ['owner1_meal_1', 'owner1_meal_mine']);
      expect(device.source.hydration, hasLength(1));
      expect(device.source.bodyMetrics, hasLength(1));
      expect(device.source.savedFoods, hasLength(1));
      expect(device.source.profile, isNotNull);
    });
  });

  group('deleted records stay deleted', () {
    test('a deletion the backup lists is not restored', () async {
      final device = _deviceWith(sampleSnapshot(
        meals: [sampleMeal('1'), sampleMeal('gone')],
        savedFoods: [sampleFood('gone')],
        bodyMetrics: [sampleMetric('gone')],
        deleted: const [
          BackupTombstone(
            collection: BackupCollection.meals,
            id: 'owner1_meal_gone',
            deletedAtUtc: '2026-12-22T00:00:00.000Z',
          ),
          BackupTombstone(
            collection: BackupCollection.savedFoods,
            id: 'owner1_food_gone',
            deletedAtUtc: '2026-12-22T00:00:00.000Z',
          ),
          BackupTombstone(
            collection: BackupCollection.bodyMetrics,
            id: 'owner1_bm_gone',
            deletedAtUtc: '2026-12-22T00:00:00.000Z',
          ),
        ],
      ));
      await device.restore.restore(await device.restore.findOffer());
      expect(device.source.writes, ['meal owner1_meal_1']);
    });

    test('a meal deleted on this phone since the backup is not restored, even after a '
        'restart with backup switched off', () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1'), sampleMeal('2')]));
      await device.backup.setEnabled(true);
      await device.backup.backUpNow();
      await device.backup.setEnabled(false);
      await device.deleteMeal('owner1_meal_2');

      final restarted = Device(drive: device.drive, store: device.store, source: device.source);
      final offer = await restarted.restore.findOffer();
      expect(offer.kind, RestoreOfferKind.upToDate);
    });

    test('a meal deleted and backed up, then an older dated copy is restored: still gone',
        () async {
      final device = Device(
        source: FakeSource(meals: [sampleMeal('1'), sampleMeal('2')]),
        now: DateTime(2026, 12, 22, 9),
      );
      await device.backup.setEnabled(true);
      await device.backup.backUpNow(); // 22 Dec: both meals
      device.advance(const Duration(days: 1));
      device.auth.acceptToken(fakeToken);
      await device.deleteMeal('owner1_meal_2');
      await device.backup.backUpNow(); // 23 Dec: one meal, one deletion

      // The newest files are damaged in Drive; 22 Dec is the newest good one.
      final drive = device.drive;
      for (final name in [latestFile, _dated('2026-12-23')]) {
        final id = drive.idOf(name)!;
        drive.files[id] = (name: name, content: '{"damaged":');
      }
      final offer = await device.restore.findOffer();
      // BUG: lib/services/backup/tombstone_log.dart:53-62 with
      // lib/services/backup/restore_service.dart:203-211. Once a backup has
      // carried a deletion to Drive the phone forgets it (markBackedUp), and
      // a restore only knows the deletions listed in the one file it reads
      // plus those still pending on the phone. Expected: restoring from an
      // earlier dated copy does not bring back a meal deleted after that
      // copy was made. Actual: the deleted meal is offered and restored.
      expect(offer.latestWasUnreadable, isTrue);
      expect(sortedIds(offer.plan?.meals ?? const <MealEntry>[]), isEmpty);
    });

    test('deletions by two accounts on one phone are both remembered', () async {
      // Backup is not running (no Drive token), so deletions wait on the phone.
      final device = Device(
        source: FakeSource(meals: [sampleMeal('1'), sampleMeal('2')]),
      );
      await device.backup.setEnabled(true);
      await device.backup.backUpNow();
      device.auth.clear();
      await device.deleteMeal('owner1_meal_2');

      // Someone else uses the phone and deletes one of their own meals.
      final firstAccountMeals = List.of(device.source.meals);
      device.signInAs('owner2');
      device.source.meals
        ..clear()
        ..add(sampleMeal('b1', owner: 'owner2'));
      await device.deleteMeal('owner2_meal_b1');

      // The first account comes back and reconnects Drive.
      device.signInAs(sampleOwner, token: fakeToken);
      device.source.meals
        ..clear()
        ..addAll(firstAccountMeals);
      final restarted = Device(drive: device.drive, store: device.store, source: device.source);
      final offer = await restarted.restore.findOffer();
      // BUG: lib/services/device_settings.dart:57-68 and :84-85. Pending
      // deletions are kept in one slot ({owner, value}) for the whole
      // device, so the second account's deletion overwrites the first
      // account's list. Expected: the first account's deleted meal stays
      // deleted. Actual: its deletion is forgotten and the meal is offered
      // back from the backup made before it was deleted.
      expect(offer.kind, RestoreOfferKind.upToDate);
      expect(
        [for (final t in await restarted.settings.pendingTombstones(sampleOwner)) t.id],
        ['owner1_meal_2'],
      );
    });

    test('more deletions than the phone keeps (500) between backups', () async {
      final meals = manyMeals(520);
      final device = Device(source: FakeSource(meals: List.of(meals)));
      await device.backup.setEnabled(true);
      await device.backup.backUpNow();
      await device.backup.setEnabled(false);
      for (final meal in meals) {
        await device.deleteMeal(meal.id);
      }
      expect((await device.restore.findOffer()).kind, RestoreOfferKind.upToDate);
      // The app is closed and opened again.
      final restarted = Device(drive: device.drive, store: device.store, source: device.source);
      final offer = await restarted.restore.findOffer();
      // BUG: lib/services/device_settings.dart:20 and :61-63
      // (maxPendingTombstones = 500, the oldest dropped). Expected: every
      // deleted meal stays deleted. Actual: with more than 500 deletions
      // since the last backup, the earliest ones are forgotten and are
      // offered back from the backup.
      expect(sortedIds(offer.plan?.meals ?? const <MealEntry>[]), isEmpty);
    });
  });

  group('damaged backups', () {
    Device withFiles(Map<String, String> files) {
      final device = Device();
      files.forEach(device.drive.put);
      device.drive.restart();
      return device;
    }

    final good23 = BackupCodec.encode(sampleSnapshot(
      meals: [sampleMeal('1')],
      createdAtUtc: '2026-12-23T06:00:00.000Z',
    ));
    final good21 = BackupCodec.encode(sampleSnapshot(
      meals: [sampleMeal('1'), sampleMeal('old')],
      createdAtUtc: '2026-12-21T06:00:00.000Z',
    ));
    final truncated = good23.substring(0, good23.length ~/ 2);
    final damaged = <String, String>{
      'truncated': truncated,
      'empty': '',
      'not JSON': 'this is not a backup',
      'wrong checksum': good23.replaceFirst('"calories":500.0', '"calories":501.0'),
      'wrong version': crafted(sampleSnapshot(), (file) => file['schemaVersion'] = 2),
      'wrong type': crafted(sampleSnapshot(), (file) => file['meals'] = 'none'),
      'counts mismatch': crafted(
        sampleSnapshot(),
        (file) => (file['counts'] as Map<String, dynamic>)['meals'] = 4,
      ),
    };

    for (final entry in damaged.entries) {
      test('${entry.key}: refused whole, the newest good dated copy is offered', () async {
        final device = withFiles({
          latestFile: entry.value,
          _dated('2026-12-24'): entry.value,
          _dated('2026-12-21'): good21,
          _dated('2026-12-23'): good23,
          _dated('2026-12-22'): truncated,
        });
        final offer = await device.restore.findOffer();
        expect(offer.kind, RestoreOfferKind.available);
        expect(offer.latestWasUnreadable, isTrue);
        expect(offer.copyDateKey, '2026-12-23');
        expect(sortedIds(offer.plan!.meals), ['owner1_meal_1']);
        expect(device.source.writes, isEmpty, reason: 'nothing was changed');
      });

      test('${entry.key}: with no good copy, "could not be read" and nothing changes',
          () async {
        final device = withFiles({
          latestFile: entry.value,
          _dated('2026-12-24'): entry.value,
          _dated('2026-12-23'): entry.value,
        });
        final offer = await device.restore.findOffer();
        expect(offer.kind, RestoreOfferKind.unreadable);
        expect(offer.plan, isNull);
        expect(offer.backup, isNull);
        final outcome = await device.restore.restore(offer);
        expect(outcome.written, 0);
        expect(device.source.writes, isEmpty);
        await device.restore.checkAfterSignIn();
        expect(device.restore.pendingOffer.value, isNull);
        // And the damaged files are left alone for the person to look at.
        expect(device.drive.calls.any((c) => c.startsWith('upload') || c.startsWith('delete')),
            isFalse);
      });
    }

    test('a damaged latest file is not half-used: none of its records are written', () async {
      // The first half of this file is valid-looking JSON holding a meal.
      final device = withFiles({latestFile: truncated});
      final offer = await device.restore.findOffer();
      expect(offer.kind, RestoreOfferKind.unreadable);
      await device.restore.restore(offer);
      expect(device.source.meals, isEmpty);
    });

    test('the sign-in check offers the earlier copy when the latest is damaged', () async {
      final device = withFiles({latestFile: truncated, _dated('2026-12-23'): good23});
      await device.restore.checkAfterSignIn();
      final offer = device.restore.pendingOffer.value!;
      expect(offer.latestWasUnreadable, isTrue);
      expect(offer.copyDateKey, '2026-12-23');
    });

    test('a backup damaged after the next backup run does not lose earlier good copies',
        () async {
      // A damaged latest file must not stop the next backup, and that
      // backup must not remove the good dated copies.
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      device.drive
        ..put(latestFile, truncated)
        ..put(_dated('2026-12-23'), good23);
      await device.backup.setEnabled(true);
      expect(await device.backup.backUpNow(), isTrue);
      expect(BackupCodec.decode(device.drive.contentOf(latestFile)!).ok, isTrue);
      expect(device.drive.contentOf(_dated('2026-12-23')), good23);
    });
  });
}
