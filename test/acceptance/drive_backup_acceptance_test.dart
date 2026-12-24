// Requirement B: "all data recorded saved to the corresponding google
// drive". Written from the requirement, against fakes; sample data only.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_service.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/backup_status.dart';
import 'package:the_wong_nutrition/services/backup/drive_auth.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/drive_session.dart';
import 'package:the_wong_nutrition/services/backup/tombstone_log.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';

import 'support.dart';

const _failures = [
  DriveFailure.unauthorized,
  DriveFailure.forbidden,
  DriveFailure.notFound,
  DriveFailure.rateLimited,
  DriveFailure.server,
  DriveFailure.timeout,
  DriveFailure.offline,
  DriveFailure.invalidResponse,
];

/// A device whose Drive already holds yesterday's backup and eight older
/// dated copies, so a run makes every kind of call: folder, list, download,
/// upload (latest), upload (dated), delete, delete.
Future<Device> _deviceWithHistory() async {
  final drive = HookedDrive();
  final source = FakeSource(
    profile: sampleProfile(),
    meals: [sampleMeal('1'), sampleMeal('2')],
    hydration: [sampleWater('2026-12-20', 750)],
    bodyMetrics: [sampleMetric('1')],
    savedFoods: [sampleFood('1')],
  );
  final earlier = Device(drive: drive, source: source, now: DateTime(2026, 12, 15, 9));
  await earlier.backup.setEnabled(true);
  for (var day = 15; day <= 23; day++) {
    earlier.now = DateTime(2026, 12, day, 9);
    earlier.auth.now = earlier.now;
    earlier.auth.acceptToken(fakeToken);
    expect(await earlier.backup.backUpNow(), isTrue);
  }
  // Two older copies that retention has not seen yet.
  drive
    ..put('nutrition-backup-2026-12-01.json', drive.contentOf(latestFile)!)
    ..put('nutrition-backup-2026-12-02.json', drive.contentOf(latestFile)!);
  earlier.backup.dispose();

  // A fresh start of the app on the 24th.
  final device = Device(drive: drive, source: source, now: DateTime(2026, 12, 24, 14, 5));
  await device.backup.setEnabled(true);
  drive.restart();
  return device;
}

/// The verbs of one full run, in order, on [_deviceWithHistory].
const _runVerbs = ['folder', 'list', 'download', 'upload', 'upload', 'delete', 'delete'];

List<String> _datedNames(FakeDrive drive) =>
    drive.names.where((n) => n != latestFile && n.startsWith('nutrition-backup-')).toList();

void main() {
  group('what a backup holds', () {
    test('the latest file and the dated copy hold every kind of record', () async {
      final device = Device(
        source: FakeSource(
          profile: sampleProfile(),
          meals: [sampleMeal('1'), sampleMeal('2', dateKey: '2026-12-21')],
          hydration: [sampleWater('2026-12-20', 750), sampleWater('2026-12-21', 1250)],
          bodyMetrics: [sampleMetric('1')],
          savedFoods: [sampleFood('1'), sampleFood('2')],
        ),
      );
      await device.backup.setEnabled(true);
      expect(await device.backup.backUpNow(), isTrue);

      expect(device.drive.names, unorderedEquals([latestFile, 'nutrition-backup-2026-12-24.json']));
      for (final name in device.drive.names) {
        final backup = device.decoded(name)!;
        expect(backup.profile, isNotNull, reason: name);
        expect(sortedIds(backup.meals), ['owner1_meal_1', 'owner1_meal_2'], reason: name);
        expect({for (final d in backup.hydration) d.dateKey: d.waterMl},
            {'2026-12-20': 750, '2026-12-21': 1250}, reason: name);
        expect([for (final m in backup.bodyMetrics) m.id], ['owner1_bm_1'], reason: name);
        expect([for (final f in backup.savedFoods) f.id]..sort(),
            ['owner1_food_1', 'owner1_food_2'], reason: name);
      }
    });

    test('the two files of one run are byte for byte the same backup', () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      await device.backup.backUpNow();
      expect(
        device.drive.contentOf('nutrition-backup-2026-12-24.json'),
        device.drive.contentOf(latestFile),
      );
    });

    test('an account with nothing recorded still backs up, as an empty backup', () async {
      final device = Device();
      await device.backup.setEnabled(true);
      expect(await device.backup.backUpNow(), isTrue);
      final backup = device.latest();
      expect(backup.profile, isNull);
      expect(backup.meals, isEmpty);
      expect(backup.hydration, isEmpty);
    });

    test('with the switch off nothing is ever sent to Drive', () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.load();
      device.backup.noteChange();
      expect(await device.backup.backUpNow(), isFalse);
      await device.backup.noteDeleted(BackupCollection.meals, 'owner1_meal_1');
      expect(device.drive.calls, isEmpty);
      expect(device.phase, BackupPhase.off);
    });

    test('the switch is remembered across a restart, off by default', () async {
      final store = HookedSettingsStore();
      final first = Device(store: store);
      await first.backup.load();
      expect(first.backup.enabled, isFalse);
      await first.backup.setEnabled(true);

      final second = Device(store: store);
      await second.backup.load();
      expect(second.backup.enabled, isTrue);
    });
  });

  group('secrets', () {
    test('no backup byte holds the access token or the Gemini key', () async {
      final drive = FakeDrive();
      final settings = MemorySettingsStore();
      final secrets = MemorySecretStore();
      final store = appStore(drive: drive, settings: settings, secrets: secrets);
      await store.loadDeviceSettings();
      expect(await store.photoAnalyzer.saveUserGeminiApiKey(fakeGeminiKey), isTrue);
      await store.saveProfile(
        UserProfile.defaults().copyWith(displayName: 'Sample Person', email: fakeEmail),
      );
      await store.logFood(food: bowl(), mealType: MealType.lunch);
      await store.addWater(250);
      await store.backup.setEnabled(true);
      expect(await store.backup.backUpNow(), isTrue);

      expect(drive.files, isNotEmpty);
      for (final file in drive.files.values) {
        final bytes = utf8.encode(file.content);
        final text = utf8.decode(bytes);
        expect(text.contains(fakeToken), isFalse, reason: '${file.name} holds the token');
        expect(text.contains(fakeGeminiKey), isFalse, reason: '${file.name} holds the key');
        expect(text.toLowerCase().contains('bearer'), isFalse, reason: file.name);
        expect(text.toLowerCase().contains('gemini'), isFalse, reason: file.name);
        expect(text.toLowerCase().contains('token'), isFalse, reason: file.name);
        // The same bytes in other encodings a careless writer might use.
        expect(text.contains(base64Encode(utf8.encode(fakeToken))), isFalse);
        expect(text.contains(base64Encode(utf8.encode(fakeGeminiKey))), isFalse);
      }
    });

    test('the access token is never written to device storage', () async {
      final settings = MemorySettingsStore();
      final secrets = MemorySecretStore();
      final auth = FakeDriveAuth(token: fakeToken);
      final store = appStore(settings: settings, secrets: secrets, auth: auth);
      await store.loadDeviceSettings();
      await store.backup.setEnabled(true);
      await store.logFood(food: bowl(), mealType: MealType.lunch);
      await store.backup.backUpNow();
      final meal = store.allMeals.single;
      await store.deleteMeal(meal);
      await settle();
      await store.backup.reconnect();
      await store.backup.backUpNow();

      for (final entry in settings.values.entries) {
        expect(entry.value.contains(fakeToken), isFalse, reason: entry.key);
        expect(entry.value.contains(auth.tokenOnReconnect), isFalse, reason: entry.key);
      }
      expect(await secrets.readGeminiKey(), isNot(contains(fakeToken)));
    });

    test('only the names this app owns are ever uploaded or deleted', () async {
      final device = await _deviceWithHistory();
      device.drive.put('holiday-notes.txt', 'not ours');
      device.drive.put('nutrition-backup.json.bak', 'not ours');
      device.drive.calls.clear();
      expect(await device.backup.backUpNow(), isTrue);
      expect(device.drive.contentOf('holiday-notes.txt'), 'not ours');
      expect(device.drive.contentOf('nutrition-backup.json.bak'), 'not ours');
      final named = RegExp(r'^nutrition-backup(-\d{4}-\d{2}-\d{2})?\.json$');
      for (final call in device.drive.calls) {
        final parts = call.split(' ');
        if (parts.first == 'upload' || parts.first == 'delete') {
          expect(named.hasMatch(parts.last), isTrue, reason: call);
        }
      }
    });
  });

  group('one dated copy a day, the newest seven kept', () {
    Future<Device> runDays(DateTime first, int days) async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]), now: first);
      await device.backup.setEnabled(true);
      for (var i = 0; i < days; i++) {
        device.now = DateTime(first.year, first.month, first.day + i, 9);
        device.auth.now = device.now;
        device.auth.acceptToken(fakeToken);
        expect(await device.backup.backUpNow(), isTrue, reason: 'day $i');
        // A second backup the same day must not add a file.
        device.now = device.now.add(const Duration(hours: 6));
        device.auth.now = device.now;
        device.auth.acceptToken(fakeToken);
        expect(await device.backup.backUpNow(), isTrue, reason: 'day $i again');
      }
      return device;
    }

    test('ten days across a month and year end keep 26 Dec to 1 Jan... the newest 7',
        () async {
      final device = await runDays(DateTime(2026, 12, 26), 10);
      expect(_datedNames(device.drive), [
        for (final day in [
          '2026-12-29', '2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02',
          '2027-01-03', '2027-01-04', //
        ])
          'nutrition-backup-$day.json',
      ]);
      expect(device.drive.names.where((n) => n == latestFile), hasLength(1));
    });

    test('ten days across 29 Feb in a leap year', () async {
      final device = await runDays(DateTime(2028, 2, 24), 10);
      expect(_datedNames(device.drive), [
        for (final day in [
          '2028-02-27', '2028-02-28', '2028-02-29', '2028-03-01', '2028-03-02',
          '2028-03-03', '2028-03-04', //
        ])
          'nutrition-backup-$day.json',
      ]);
    });

    test('seven days keep all seven; the eighth day drops the oldest only', () async {
      final device = await runDays(DateTime(2026, 4, 27), 7);
      expect(_datedNames(device.drive), hasLength(7));
      device.now = DateTime(2026, 5, 4, 9);
      device.auth
        ..now = device.now
        ..acceptToken(fakeToken);
      await device.backup.backUpNow();
      final names = _datedNames(device.drive);
      expect(names, hasLength(7));
      expect(names.first, 'nutrition-backup-2026-04-28.json');
      expect(names.last, 'nutrition-backup-2026-05-04.json');
    });

    test('a gap of weeks between backups still leaves at most seven', () async {
      final device = await runDays(DateTime(2026, 1, 28), 8);
      device.now = DateTime(2026, 3, 15, 9);
      device.auth
        ..now = device.now
        ..acceptToken(fakeToken);
      await device.backup.backUpNow();
      expect(_datedNames(device.drive), hasLength(7));
      expect(_datedNames(device.drive).last, 'nutrition-backup-2026-03-15.json');
    });

    test('the same day never has two copies, however many backups run', () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      for (var i = 0; i < 12; i++) {
        device.source.meals.add(sampleMeal('extra$i'));
        expect(await device.backup.backUpNow(), isTrue);
      }
      expect(device.drive.names, unorderedEquals([latestFile, 'nutrition-backup-2026-12-24.json']));
      expect(device.latest().meals, hasLength(13));
      expect(device.decoded('nutrition-backup-2026-12-24.json')!.meals, hasLength(13));
    });
  });

  group('debounce', () {
    testWidgets('twelve rapid changes make one backup, 20 s after the last', (tester) async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      await tester.pump(const Duration(seconds: 25));
      device.drive.calls.clear();

      for (var i = 0; i < 12; i++) {
        device.source.meals.add(sampleMeal('rapid$i'));
        device.backup.noteChange();
        await tester.pump(const Duration(seconds: 1));
      }
      // 19 s after the last change: still quiet.
      await tester.pump(const Duration(seconds: 18));
      expect(device.drive.calls, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(device.drive.calls.where((c) => c == 'upload $latestFile'), hasLength(1));
      expect(device.latest().meals, hasLength(13));

      // And nothing more afterwards.
      device.drive.calls.clear();
      await tester.pump(const Duration(minutes: 5));
      expect(device.drive.calls, isEmpty);
    });

    testWidgets('a change during a running backup is backed up once more, once', (tester) async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      await tester.pump(const Duration(seconds: 25));
      device.drive.calls.clear();

      device.drive.gate = Completer<void>();
      final running = device.backup.backUpNow();
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        device.source.meals.add(sampleMeal('late$i'));
        device.backup.noteChange();
      }
      device.drive.gate!.complete();
      device.drive.gate = null;
      expect(await running, isTrue);
      await tester.pump(const Duration(seconds: 21));
      await tester.pump();
      expect(device.drive.calls.where((c) => c == 'upload $latestFile'), hasLength(2));
      expect(device.latest().meals, hasLength(6));
    });

    testWidgets('turning the switch off cancels a pending backup', (tester) async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      await tester.pump(const Duration(seconds: 5));
      await device.backup.setEnabled(false);
      await tester.pump(const Duration(minutes: 2));
      expect(device.drive.calls, isEmpty);
    });

    testWidgets('signing out cancels a pending backup', (tester) async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      device.backup.noteChange();
      await tester.pump(const Duration(seconds: 5));
      device.signOut();
      await tester.pump(const Duration(minutes: 2));
      expect(device.drive.calls, isEmpty);
      expect(device.phase, BackupPhase.signedOut);
    });

    testWidgets('with no token a change waits for the person: nothing prompts', (tester) async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]), token: null);
      await device.backup.setEnabled(true);
      device.backup.noteChange();
      await tester.pump(const Duration(minutes: 2));
      expect(device.drive.calls, isEmpty);
      expect(device.auth.reconnects, 0);
      expect(device.phase, BackupPhase.needsReconnect);
      expect(device.status.describe((_) => ''), 'Reconnect Google Drive to back up.');
    });

    testWidgets('"Back up now" does not wait for the debounce', (tester) async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      device.backup.noteChange();
      expect(await device.backup.backUpNow(), isTrue);
      device.drive.calls.clear();
      // The pending timer must not fire a second, needless backup.
      await tester.pump(const Duration(minutes: 2));
      expect(device.drive.calls, isEmpty);
    });
  });

  group('every failure class at every Drive call', () {
    for (var at = 0; at < _runVerbs.length; at++) {
      for (final failure in _failures) {
        test('${failure.name} at call ${at + 1} (${_runVerbs[at]})', () async {
          final device = await _deviceWithHistory();
          final before = Map.of(device.drive.files);
          device.drive.failAt[at] = failure;

          final bool done;
          try {
            done = await device.backup.backUpNow();
          } catch (error) {
            fail('backUpNow threw $error');
          }
          // The call sequence is the one this test was written for.
          expect(device.drive.calls[at], '${_runVerbs[at]} (failed)');

          // A file that has gone missing since it was listed is not a
          // failure of the backup: an old copy someone else removed, or a
          // previous backup that is no longer there to read. (What must
          // survive the second case has its own test in
          // two_devices_acceptance_test.dart.)
          final toleratedMissingDelete = failure == DriveFailure.notFound &&
              (_runVerbs[at] == 'delete' || _runVerbs[at] == 'download');
          expect(done, toleratedMissingDelete, reason: 'result');
          expect(device.auth.reconnects, 0, reason: 'never prompts by itself');

          final text = device.status.describe((_) => 'just now');
          if (toleratedMissingDelete) {
            expect(device.phase, BackupPhase.idle);
          } else if (failure == DriveFailure.unauthorized) {
            expect(device.phase, BackupPhase.needsReconnect);
            expect(device.auth.accessToken, isNull);
            expect(text, 'Reconnect Google Drive to back up.');
          } else {
            expect(device.phase, BackupPhase.failed);
            expect(device.status.failure, failure);
            expect(text, startsWith('Backup failed. '));
          }
          // Plain words only: no codes, class names or tokens.
          expect(text, isNot(matches(RegExp(r'\d{3}|Exception|DriveFailure|null|Error'))));
          expect(text.contains(fakeToken), isFalse);

          // A failed run never leaves a file half-written or removes a
          // backup it did not replace.
          for (final entry in before.entries) {
            final now = device.drive.files[entry.key];
            if (now == null) continue; // removed by retention
            expect(BackupCodec.decode(now.content).ok, isTrue, reason: now.name);
          }
          expect(device.drive.idOf(latestFile), isNotNull);

          // Recovery: reconnect when asked, then one more run completes.
          if (device.auth.accessToken == null) {
            await device.backup.reconnect();
          }
          expect(await device.backup.backUpNow(), isTrue, reason: 'recovery');
          expect(device.phase, BackupPhase.idle);
          expect(_datedNames(device.drive), hasLength(7));
          expect(_datedNames(device.drive).last, 'nutrition-backup-2026-12-24.json');
          expect(device.drive.names.where((n) => n == latestFile), hasLength(1));
          expect(sortedIds(device.latest().meals), ['owner1_meal_1', 'owner1_meal_2']);
        });
      }
    }

    test('a Drive client that throws is reported as a failure, not thrown on', () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      device.drive.afterCall = (index, call) {
        if (index == 1) throw StateError('unexpected');
      };
      expect(await device.backup.backUpNow(), isFalse);
      expect(device.phase, BackupPhase.failed);
      device.drive.afterCall = null;
      expect(await device.backup.backUpNow(), isTrue);
    });

    test('device storage that fails never makes a deletion or a backup throw', () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1'), sampleMeal('2')]));
      await device.backup.setEnabled(true);
      device.store.failWrites = true;
      try {
        await device.deleteMeal('owner1_meal_2');
        await device.backup.backUpNow();
      } catch (error) {
        fail('threw $error');
      }
      expect(device.phase, isNot(BackupPhase.backingUp));
    });

    test('a change made while a backup was failing is not forgotten', () async {
      // The person logs a meal while a backup is running; that run fails.
      // Once Drive works again the meal must reach Drive without another
      // change being needed.
      final device = Device(
        source: FakeSource(meals: [sampleMeal('1')]),
        debounce: const Duration(milliseconds: 20),
      );
      await device.backup.setEnabled(true);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      device.drive.calls.clear();

      device.drive.gate = Completer<void>();
      device.drive.failNext['upload'] = DriveFailure.server;
      final running = device.backup.backUpNow();
      await settle(3);
      device.source.meals.add(sampleMeal('2'));
      device.backup.noteChange();
      device.drive.gate!.complete();
      device.drive.gate = null;
      expect(await running, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 120));
      // BUG: lib/services/backup/backup_service.dart:153
      // (`if (_changedWhileRunning && failure == null) noteChange();`).
      // Expected: the change noted during the failed run is retried after
      // the debounce, so the new meal reaches Drive. Actual: the pending
      // change is dropped with the failed run; nothing is backed up until
      // some later, unrelated change or a manual "Back up now".
      expect(sortedIds(device.latest().meals), ['owner1_meal_1', 'owner1_meal_2']);
    });
  });

  group('the token', () {
    for (var at = 0; at < _runVerbs.length - 1; at++) {
      test('expiring at 55 minutes after call ${at + 1} stops the run and asks to reconnect',
          () async {
        final device = await _deviceWithHistory();
        device.auth.now = device.auth.now.add(const Duration(minutes: 54, seconds: 59));
        device.drive.afterCall = (index, call) {
          if (index == at) device.auth.now = device.auth.now.add(const Duration(seconds: 1));
        };
        final bool done;
        try {
          done = await device.backup.backUpNow();
        } catch (error) {
          fail('backUpNow threw $error');
        }
        expect(done, isFalse);
        expect(device.drive.calls, hasLength(at + 1), reason: 'no call with an expired token');
        expect(device.phase, BackupPhase.needsReconnect);
        expect(device.auth.reconnects, 0);
        expect(device.drive.tokens.toSet(), {fakeToken});

        // After the person reconnects, the next run finishes the job.
        device.drive.afterCall = null;
        expect(await device.backup.reconnect(), DriveConnectResult.connected);
        expect(await device.backup.backUpNow(), isTrue);
        expect(device.drive.tokens.last, device.auth.tokenOnReconnect);
        expect(_datedNames(device.drive), hasLength(7));
      });
    }

    test('a token 54 minutes 59 seconds old is still used; at 55 minutes it is not', () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      device.auth.now = device.auth.now.add(const Duration(minutes: 54, seconds: 59));
      expect(await device.backup.backUpNow(), isTrue);

      device.auth.acceptToken(fakeToken);
      device.drive.calls.clear();
      device.auth.now = device.auth.now.add(const Duration(minutes: 55));
      expect(await device.backup.backUpNow(), isFalse);
      expect(device.drive.calls, isEmpty);
      expect(device.phase, BackupPhase.needsReconnect);
    });

    test('a cancelled or failed reconnect leaves the status asking, and never throws', () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]), token: null);
      await device.backup.setEnabled(true);
      for (final result in [DriveConnectResult.cancelled, DriveConnectResult.failed]) {
        device.auth.reconnectResult = result;
        expect(await device.backup.reconnect(), result);
        expect(device.phase, BackupPhase.needsReconnect);
        expect(device.drive.calls, isEmpty);
      }
    });
  });

  group('signing out or switching account in the middle of a backup', () {
    for (var at = 0; at < _runVerbs.length; at++) {
      test('sign-out after call ${at + 1} (${_runVerbs[at]}): nothing more is sent', () async {
        final device = await _deviceWithHistory();
        device.drive.afterCall = (index, call) {
          if (index == at) device.signOut();
        };
        expect(await device.backup.backUpNow(), isFalse);
        expect(device.drive.calls, hasLength(at + 1));
        expect(device.phase, BackupPhase.signedOut);
        expect(device.auth.accessToken, isNull);
      });

      test('switch to another account after call ${at + 1}: its token is never used '
          'for the first account, and the old run says nothing about the new one', () async {
        final device = await _deviceWithHistory();
        device.drive.afterCall = (index, call) {
          if (index == at) device.signInAs('owner2', token: fakeTokenB);
        };
        expect(await device.backup.backUpNow(), isFalse);
        expect(device.drive.calls, hasLength(at + 1));
        expect(device.drive.tokens.contains(fakeTokenB), isFalse);
        // The new account sees its own state: not a failure, no "last
        // backed up" time borrowed from the first account.
        expect(device.phase, BackupPhase.idle);
        expect(device.status.lastBackupAt, isNull);
        expect(device.status.failure, isNull);
        expect(device.auth.accessToken, fakeTokenB);
      });
    }

    test('sign-out while the pending deletions are being read: nothing is uploaded', () async {
      final device = await _deviceWithHistory();
      await device.deleteMeal('owner1_meal_2');
      device.drive.calls.clear();
      var armed = true;
      device.store.afterRead = (key) {
        if (armed && key == DeviceSettings.tombstonesKey) {
          armed = false;
          device.signOut();
        }
      };
      // A new log object reads from storage again.
      final service = BackupService(
        session: device.session,
        source: device.source,
        settings: device.settings,
        tombstones: TombstoneLog(device.settings),
        clock: () => device.now,
      );
      await service.setEnabled(true);
      expect(await service.backUpNow(), isFalse);
      expect(device.drive.calls.where((c) => c.startsWith('upload')), isEmpty);
    });

    test('sign-out while the deletions are being marked as backed up: the dated copy and '
        'retention do not run', () async {
      final device = await _deviceWithHistory();
      await device.deleteMeal('owner1_meal_2');
      device.drive.calls.clear();
      device.store.afterWrite = (key) {
        if (key == DeviceSettings.tombstonesKey) device.signOut();
      };
      expect(await device.backup.backUpNow(), isFalse);
      expect(device.drive.calls.where((c) => c.startsWith('upload')), hasLength(1));
      expect(device.drive.calls.where((c) => c.startsWith('delete')), isEmpty);
    });

    test('a deletion not yet in Drive stays pending when the run is cut short', () async {
      final device = await _deviceWithHistory();
      await device.deleteMeal('owner1_meal_2');
      device.drive.calls.clear();
      device.drive.afterCall = (index, call) {
        if (call.startsWith('list')) device.signOut();
      };
      expect(await device.backup.backUpNow(), isFalse);
      final pending = await device.settings.pendingTombstones(sampleOwner);
      expect([for (final t in pending) t.id], ['owner1_meal_2']);
    });

    test('a reconnect that finishes after an account switch gives the new account no token',
        () async {
      final auth = _SlowAuth();
      final drive = HookedDrive();
      final source = FakeSource(meals: [sampleMeal('1')]);
      final session = DriveSession(auth: auth, client: drive)..switchAccount(sampleOwner);
      final settings = DeviceSettings(MemorySettingsStore());
      final service = BackupService(
        session: session,
        source: source,
        settings: settings,
        tombstones: TombstoneLog(settings),
      );
      await service.setEnabled(true);

      final reconnecting = service.reconnect();
      await settle(2);
      source.ownerId = 'owner2';
      session.switchAccount('owner2');
      service.accountChanged();
      auth.finish(fakeToken);
      expect(await reconnecting, isNot(DriveConnectResult.connected));
      expect(auth.accessToken, isNull, reason: 'the first account\'s token must not carry over');
      expect(await service.backUpNow(), isFalse);
      expect(drive.calls, isEmpty);
    });

    test('after a switch the new account\'s backup holds only its own records', () async {
      final device = await _deviceWithHistory();
      device.signInAs('owner2', token: fakeTokenB);
      device.source.meals
        ..clear()
        ..add(sampleMeal('b1', owner: 'owner2'));
      device.source.profile = null;
      device.source.hydration.clear();
      device.source.bodyMetrics.clear();
      device.source.savedFoods.clear();
      // The second account has its own Drive.
      final own = HookedDrive();
      final second = Device(
        drive: own,
        source: device.source,
        store: device.store,
        token: fakeTokenB,
      );
      await second.backup.load();
      expect(second.backup.enabled, isTrue, reason: 'the switch belongs to the device');
      expect(await second.backup.backUpNow(), isTrue);
      expect(sortedIds(second.latest().meals), ['owner2_meal_b1']);
      expect(own.tokens.toSet(), {fakeTokenB});
      expect(second.latest().deleted, isEmpty);
    });
  });
}

/// A token holder whose reconnect waits until the test lets it finish.
class _SlowAuth extends DriveTokenHolder {
  final Completer<String> _answer = Completer<String>();

  void finish(String token) => _answer.complete(token);

  @override
  bool get isSupported => true;

  @override
  Future<DriveConnectResult> reconnect() async {
    acceptToken(await _answer.future);
    return DriveConnectResult.connected;
  }
}
