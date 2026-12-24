import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/backup/account_notice.dart';
import 'package:the_wong_nutrition/services/backup/backup_data_source.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/drive_auth.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/drive_session.dart';
import 'package:the_wong_nutrition/services/backup/tombstone_log.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';

import 'support.dart';

void main() {
  group('DeviceSettings', () {
    test('both switches are off until turned on', () async {
      final settings = DeviceSettings(MemorySettingsStore());
      expect(await settings.healthWriteEnabled(), isFalse);
      expect(await settings.driveBackupEnabled(), isFalse);
      await settings.setHealthWriteEnabled(true);
      await settings.setDriveBackupEnabled(true);
      expect(await settings.healthWriteEnabled(), isTrue);
      expect(await settings.driveBackupEnabled(), isTrue);
    });

    test('the restore answer is kept for its own account only', () async {
      final settings = DeviceSettings(MemorySettingsStore());
      await settings.setDismissedRestoreChecksum('a', 'abc12345');
      expect(await settings.dismissedRestoreChecksum('a'), 'abc12345');
      expect(await settings.dismissedRestoreChecksum('b'), '');
    });

    test('damaged stored values read as not saved', () async {
      final settings = DeviceSettings(
        MemorySettingsStore({
          DeviceSettings.dismissedRestoreKey: 'not json',
          DeviceSettings.tombstonesKey: '{"owner":"a","value":[{"id":1}, "x"]}',
          DeviceSettings.driveBackupKey: 'yes',
        }),
      );
      expect(await settings.dismissedRestoreChecksum('a'), '');
      expect(await settings.pendingTombstones('a'), isEmpty);
      expect(await settings.driveBackupEnabled(), isFalse);
    });
  });

  group('TombstoneLog', () {
    test('quick deletions are all kept, in order, per account', () async {
      final store = MemorySettingsStore();
      final log = TombstoneLog(DeviceSettings(store), clock: () => DateTime.utc(2026, 12, 24));
      await Future.wait([
        for (var i = 0; i < 5; i++) log.add('a', BackupCollection.meals, 'a_meal_$i'),
      ]);
      expect((await log.pending('a')).map((t) => t.id), [for (var i = 0; i < 5; i++) 'a_meal_$i']);
      expect(await log.pending('b'), isEmpty);

      // A new log on the same device storage sees them: they survive a restart.
      final restarted = TombstoneLog(DeviceSettings(store));
      expect(await restarted.pending('a'), hasLength(5));
    });

    test('markBackedUp drops only what the backup holds', () async {
      final log = TombstoneLog(DeviceSettings(MemorySettingsStore()));
      await log.add('a', BackupCollection.meals, 'a_meal_1');
      final backedUp = await log.pending('a');
      await log.add('a', BackupCollection.meals, 'a_meal_2');
      await log.markBackedUp('a', backedUp);
      expect((await log.pending('a')).single.id, 'a_meal_2');
    });
  });

  group('Drive token', () {
    test('is kept in memory and expires after 55 minutes', () {
      final auth = FakeDriveAuth();
      expect(auth.accessToken, isNull);
      auth.acceptToken('abc');
      expect(auth.accessToken, 'abc');
      expect(auth.obtainedAt, auth.now);
      auth.now = auth.now.add(const Duration(minutes: 54));
      expect(auth.accessToken, 'abc');
      auth.now = auth.now.add(const Duration(minutes: 1));
      expect(auth.accessToken, isNull);
    });

    test('an empty token clears it', () {
      final auth = FakeDriveAuth(token: 'abc');
      auth.acceptToken('');
      expect(auth.accessToken, isNull);
      auth.acceptToken('abc');
      auth.acceptToken(null);
      expect(auth.accessToken, isNull);
    });

    test('with cloud sync off there is never a token', () async {
      const auth = UnsupportedDriveAuth();
      auth.acceptToken('abc');
      expect(auth.isSupported, isFalse);
      expect(auth.accessToken, isNull);
      expect(await auth.reconnect(), DriveConnectResult.unsupported);
    });

    test('the sign-in asks for the drive.file scope only', () {
      final provider = FirebaseDriveAuth.provider(chooseAccount: true);
      expect(provider.scopes, contains('https://www.googleapis.com/auth/drive.file'));
      expect(
        provider.scopes.where((s) => s.contains('drive')),
        ['https://www.googleapis.com/auth/drive.file'],
      );
      expect(provider.parameters['prompt'], 'select_account');
    });
  });

  group('DriveSession', () {
    test('a new account starts a new generation with no token or folder', () async {
      final auth = FakeDriveAuth();
      final drive = FakeDrive();
      final session = DriveSession(auth: auth, client: drive);
      expect(session.switchAccount('a'), isTrue);
      auth.acceptToken('token-a');
      final generation = session.generation;
      expect((await session.folder()).value, 'folder1');

      expect(session.switchAccount('a'), isFalse, reason: 'same account: nothing changes');
      expect(auth.accessToken, 'token-a');
      expect(session.isCurrent(generation), isTrue);

      expect(session.switchAccount('b'), isTrue);
      expect(auth.accessToken, isNull);
      expect(session.isCurrent(generation), isFalse);
      expect((await session.folder()).failure, DriveFailure.unauthorized);
    });

    test('a request is not made without a token', () async {
      final drive = FakeDrive();
      final session = DriveSession(auth: FakeDriveAuth(), client: drive);
      final result = await session.run((t) => drive.listBackups(t, 'folder1'));
      expect(result.failure, DriveFailure.unauthorized);
      expect(drive.calls, isEmpty);
    });

    test('the folder is looked up once per account', () async {
      final drive = FakeDrive();
      final session = DriveSession(auth: FakeDriveAuth(token: 't'), client: drive);
      await session.folder();
      await session.folder();
      expect(drive.calls, ['folder create']);
      session.forgetFolder();
      await session.folder();
      expect(drive.calls, hasLength(2));
    });
  });

  group('AccountNotice', () {
    test('says how many meals were loaded and from when', () {
      final notice = AccountNotice.describe(
        AccountRecords(
          meals: [
            sampleMeal('1', dateKey: '2026-11-03'),
            sampleMeal('2', dateKey: '2026-12-24'),
            sampleMeal('3', dateKey: '2026-12-01'),
          ],
        ),
      );
      expect(notice, 'Loaded 3 meals from 3 Nov to 24 Dec from your account');
    });

    test('handles one meal, one day and a range across years', () {
      expect(
        AccountNotice.describe(AccountRecords(meals: [sampleMeal('1', dateKey: '2026-12-24')])),
        'Loaded 1 meal from 24 Dec from your account',
      );
      expect(AccountNotice.formatRange('2025-12-30', '2026-01-02'), 'from 30 Dec 2025 to 2 Jan 2026');
    });

    test('an empty account gets no notice; other records get a count', () {
      expect(AccountNotice.describe(const AccountRecords()), isNull);
      expect(
        AccountNotice.describe(AccountRecords(savedFoods: [sampleFood('1'), sampleFood('2')])),
        'Loaded 2 records from your account',
      );
    });
  });
}
