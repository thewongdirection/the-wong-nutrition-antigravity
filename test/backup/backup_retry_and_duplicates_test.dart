// A failed backup is tried again by itself, two files of one name become
// one, and an account too large for one file says so. Sample data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_service.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/backup_status.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';

import '../acceptance/support.dart';

const _today = 'nutrition-backup-2026-12-24.json';

int _uploads(Device device) => device.drive.calls.where((c) => c == 'upload $latestFile').length;

void main() {
  group('a failed run is tried again', () {
    testWidgets('after 1, 5 and 15 minutes, then it waits for a change', (tester) async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      device.drive.failAlways['upload'] = DriveFailure.offline;
      expect(await device.backup.backUpNow(), isFalse);
      expect(_uploads(device), 0);
      var tries = device.drive.calls.where((c) => c == 'upload (failed)').length;
      expect(tries, 1);

      for (final wait in BackupService.retryDelays) {
        await tester.pump(wait - const Duration(seconds: 1));
        expect(device.drive.calls.where((c) => c == 'upload (failed)'), hasLength(tries));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        tries++;
        expect(device.drive.calls.where((c) => c == 'upload (failed)'), hasLength(tries));
        expect(device.phase, BackupPhase.failed);
      }

      // The tries are used up: nothing more by itself.
      await tester.pump(const Duration(hours: 6));
      expect(device.drive.calls.where((c) => c == 'upload (failed)'), hasLength(tries));

      // The next change starts over, and this time Drive works.
      device.drive.failAlways.clear();
      device.source.meals.add(sampleMeal('2'));
      device.backup.noteChange();
      await tester.pump(const Duration(seconds: 21));
      await tester.pump();
      expect(device.latest().meals, hasLength(2));
      expect(device.phase, BackupPhase.idle);
      await tester.pump(const Duration(hours: 1));
      expect(_uploads(device), 1, reason: 'a run that worked is not repeated');
    });

    testWidgets('and stops being tried once one works', (tester) async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      device.drive.failNext['list'] = DriveFailure.server;
      expect(await device.backup.backUpNow(), isFalse);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(device.phase, BackupPhase.idle);
      expect(_uploads(device), 1);
      await tester.pump(const Duration(hours: 1));
      expect(_uploads(device), 1);
    });

    for (final failure in [DriveFailure.unauthorized, DriveFailure.forbidden]) {
      testWidgets('but not after ${failure.name}, which needs the person', (tester) async {
        final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
        await device.backup.setEnabled(true);
        device.drive.failNext['list'] = failure;
        expect(await device.backup.backUpNow(), isFalse);
        final calls = device.drive.calls.length;
        await tester.pump(const Duration(hours: 1));
        expect(device.drive.calls, hasLength(calls));
        expect(device.auth.reconnects, 0);
      });
    }

    testWidgets('signing out, or switching the backup off, cancels the next try',
        (tester) async {
      for (final stop in <Future<void> Function(Device)>[
        (device) async => device.signOut(),
        (device) => device.backup.setEnabled(false),
        (device) async => device.backup.dispose(),
      ]) {
        final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
        await device.backup.setEnabled(true);
        device.drive.failNext['list'] = DriveFailure.timeout;
        expect(await device.backup.backUpNow(), isFalse);
        await stop(device);
        final calls = device.drive.calls.length;
        await tester.pump(const Duration(hours: 1));
        expect(device.drive.calls, hasLength(calls));
      }
    });

    testWidgets('"Back up now" does not wait for the next try, and replaces it', (tester) async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      device.drive.failNext['list'] = DriveFailure.offline;
      expect(await device.backup.backUpNow(), isFalse);
      expect(await device.backup.backUpNow(), isTrue);
      await tester.pump(const Duration(hours: 1));
      expect(_uploads(device), 1);
    });
  });

  group('two files of one name', () {
    BackupTombstone gone(String suffix) => BackupTombstone(
          collection: BackupCollection.meals,
          id: 'owner1_meal_$suffix',
          deletedAtUtc: '2026-12-20T00:00:00.000Z',
        );

    test('the next backup keeps one of each, with the deletions of both', () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      final first = BackupCodec.encode(sampleSnapshot(deleted: [gone('a')]));
      final second = BackupCodec.encode(sampleSnapshot(deleted: [gone('b')]));
      device.drive
        ..put(latestFile, first)
        ..put(latestFile, second)
        ..put(_today, first)
        ..put(_today, second)
        ..put('nutrition-backup-2026-12-20.json', first)
        ..put('nutrition-backup-2026-12-20.json', second);
      final kept = device.drive.idOf(latestFile);
      await device.backup.setEnabled(true);
      expect(await device.backup.backUpNow(), isTrue);

      expect(device.drive.names, [
        'nutrition-backup-2026-12-20.json',
        _today,
        latestFile,
      ]);
      expect(device.drive.idOf(latestFile), kept, reason: 'the first by id is the one kept');
      expect([for (final t in device.latest().deleted) t.id]..sort(),
          ['owner1_meal_a', 'owner1_meal_b']);
      expect(sortedIds(device.latest().meals), ['owner1_meal_1']);
    });

    test('a copy that cannot be downloaded stops the run before anything is removed',
        () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      final content = BackupCodec.encode(sampleSnapshot(deleted: [gone('a')]));
      device.drive
        ..put(latestFile, content)
        ..put(latestFile, content);
      await device.backup.setEnabled(true);
      device.drive.restart();
      device.drive.failAt[3] = DriveFailure.offline; // the second download
      expect(await device.backup.backUpNow(), isFalse);
      expect(device.drive.names.where((n) => n == latestFile), hasLength(2));
      device.backup.dispose();
    });

    test('a run that creates no file does not list the folder a second time', () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]));
      await device.backup.setEnabled(true);
      expect(await device.backup.backUpNow(), isTrue);
      expect(device.drive.calls.where((c) => c.startsWith('list')), hasLength(2));
      device.drive.restart();
      expect(await device.backup.backUpNow(), isTrue);
      expect(device.drive.calls.where((c) => c.startsWith('list')), hasLength(1));
    });
  });

  group('deletions known to the device', () {
    test('are written again when Drive holds no readable backup any more', () async {
      final device = Device(source: FakeSource(meals: [sampleMeal('1'), sampleMeal('2')]));
      await device.backup.setEnabled(true);
      await device.deleteMeal('owner1_meal_2');
      expect(await device.backup.backUpNow(), isTrue);

      // Every file in Drive is damaged or removed by hand.
      device.drive.files.clear();
      device.drive.put(latestFile, 'not a backup');
      expect(await device.backup.backUpNow(), isTrue);
      expect([for (final t in device.latest().deleted) t.id], ['owner1_meal_2']);
    });
  });

  group('an account too large for one backup', () {
    test('is not uploaded, says so plainly, and is not tried again by itself', () async {
      final device = Device(
        source: FakeSource(
          hydration: [
            for (var i = 0; i <= BackupCodec.maxRecordsPerList; i++)
              sampleWater(DateTime.utc(1800, 1, 1 + i).toIso8601String().substring(0, 10), 250),
          ],
        ),
      );
      await device.backup.setEnabled(true);
      expect(await device.backup.backUpNow(), isFalse);
      expect(device.phase, BackupPhase.tooLarge);
      expect(
        device.status.describe((_) => ''),
        'Not backed up: this account holds more than one backup can.',
      );
      expect(device.drive.calls.where((c) => c.startsWith('upload')), isEmpty);

      // Once it fits again the backup goes through and the status clears.
      device.source.hydration.removeLast();
      expect(await device.backup.backUpNow(), isTrue);
      expect(device.phase, BackupPhase.idle);
    });
  });
}
