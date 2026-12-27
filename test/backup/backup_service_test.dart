import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_service.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/backup_status.dart';
import 'package:the_wong_nutrition/services/backup/drive_auth.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/drive_session.dart';
import 'package:the_wong_nutrition/services/backup/tombstone_log.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';

import 'support.dart';

class _Rig {
  _Rig({String? token = 'token-1', bool supported = true, FakeSource? source})
    : auth = FakeDriveAuth(token: token, supported: supported),
      source = source ?? FakeSource(meals: [sampleMeal('1')]) {
    session = DriveSession(auth: auth, client: drive)..switchAccount(this.source.ownerId);
    // switchAccount clears the token of the account before; sign in again.
    if (token != null) auth.acceptToken(token);
    settings = DeviceSettings(store);
    tombstones = TombstoneLog(settings, clock: () => now);
    service = BackupService(
      session: session,
      source: this.source,
      settings: settings,
      tombstones: tombstones,
      clock: () => now,
    );
  }

  final FakeDriveAuth auth;
  final FakeSource source;
  final FakeDrive drive = FakeDrive();
  final MemorySettingsStore store = MemorySettingsStore();
  DateTime now = DateTime(2026, 12, 24, 14, 5);
  late final DriveSession session;
  late final DeviceSettings settings;
  late final TombstoneLog tombstones;
  late final BackupService service;

  BackupPhase get phase => service.status.value.phase;

  BackupSnapshot latest() =>
      BackupCodec.decode(drive.contentOf('nutrition-backup.json')!).snapshot!;
}

void main() {
  group('status', () {
    test('is off by default and nothing is uploaded', () async {
      final rig = _Rig();
      await rig.service.load();
      expect(rig.phase, BackupPhase.off);
      expect(await rig.service.backUpNow(), isFalse);
      expect(rig.drive.calls, isEmpty);
    });

    test('says so when there is no Google sign-in on this build', () async {
      final rig = _Rig(supported: false, token: null);
      await rig.service.setEnabled(true);
      expect(rig.phase, BackupPhase.unavailable);
      expect(await rig.service.backUpNow(), isFalse);
      expect(rig.drive.calls, isEmpty);
    });

    test('says to sign in when nobody is signed in', () async {
      final rig = _Rig(source: FakeSource()..ownerId = null);
      await rig.service.setEnabled(true);
      expect(rig.phase, BackupPhase.signedOut);
    });

    test('asks to reconnect when there is no token, and does not prompt', () async {
      final rig = _Rig(token: null);
      await rig.service.setEnabled(true);
      expect(rig.phase, BackupPhase.needsReconnect);
      expect(await rig.service.backUpNow(), isFalse);
      expect(rig.auth.reconnects, 0);
      expect(rig.drive.calls, isEmpty);
    });

    test('asks to reconnect once the token is an hour old', () async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      expect(rig.phase, BackupPhase.idle);
      rig.auth.now = rig.auth.now.add(const Duration(minutes: 56));
      rig.service.refreshStatus();
      expect(rig.phase, BackupPhase.needsReconnect);
    });

    test('the switch is remembered on the device', () async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      expect(rig.store.values[DeviceSettings.driveBackupKey], 'true');
      final again = BackupService(
        session: rig.session,
        source: rig.source,
        settings: rig.settings,
        tombstones: rig.tombstones,
      );
      await again.load();
      expect(again.enabled, isTrue);
    });

    test('every phase has a plain sentence', () {
      String time(DateTime _) => 'today';
      for (final phase in BackupPhase.values) {
        expect(BackupStatus(phase).describe(time), isNotEmpty);
      }
      for (final failure in DriveFailure.values) {
        expect(describeDriveFailure(failure), isNotEmpty);
      }
      expect(
        BackupStatus(BackupPhase.idle, lastBackupAt: DateTime(2026)).describe(time),
        'Last backed up today.',
      );
    });
  });

  group('a backup run', () {
    test('writes the latest file and today\'s dated copy', () async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      expect(await rig.service.backUpNow(), isTrue);
      expect(rig.drive.names, ['nutrition-backup-2026-12-24.json', 'nutrition-backup.json']);
      expect(rig.latest().meals.single.id, 'owner1_meal_1');
      expect(
        rig.drive.contentOf('nutrition-backup-2026-12-24.json'),
        rig.drive.contentOf('nutrition-backup.json'),
      );
      expect(rig.phase, BackupPhase.idle);
      expect(rig.service.status.value.lastBackupAt, rig.now);
    });

    test('a second run the same day replaces both files instead of adding', () async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      await rig.service.backUpNow();
      rig.source.meals.add(sampleMeal('2'));
      await rig.service.backUpNow();
      expect(rig.drive.files, hasLength(2));
      expect(rig.latest().meals, hasLength(2));
    });

    test('keeps the newest seven dated copies', () async {
      final rig = _Rig();
      for (var day = 10; day <= 23; day++) {
        rig.drive.put('nutrition-backup-2026-12-$day.json', '{}');
      }
      rig.drive.put('notes.txt', 'mine');
      await rig.service.setEnabled(true);
      await rig.service.backUpNow();
      expect(rig.drive.names, [
        'notes.txt',
        for (var day = 18; day <= 24; day++) 'nutrition-backup-2026-12-$day.json',
        'nutrition-backup.json',
      ]);
    });

    test('never includes a token or a key', () async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      await rig.service.backUpNow();
      final content = rig.drive.contentOf('nutrition-backup.json')!;
      expect(content, isNot(contains('token-1')));
      expect(content.toLowerCase(), isNot(contains('gemini')));
      expect(content.toLowerCase(), isNot(contains('apikey')));
    });

    test('a refused token is dropped and the status asks to reconnect', () async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      rig.drive.failNext['list'] = DriveFailure.unauthorized;
      expect(await rig.service.backUpNow(), isFalse);
      expect(rig.auth.accessToken, isNull);
      expect(rig.phase, BackupPhase.needsReconnect);
    });

    for (final failure in [
      DriveFailure.forbidden,
      DriveFailure.rateLimited,
      DriveFailure.server,
      DriveFailure.timeout,
      DriveFailure.offline,
    ]) {
      test('${failure.name} is reported plainly and nothing throws', () async {
        final rig = _Rig();
        await rig.service.setEnabled(true);
        rig.drive.failNext['upload'] = failure;
        expect(await rig.service.backUpNow(), isFalse);
        expect(rig.phase, BackupPhase.failed);
        expect(rig.service.status.value.failure, failure);
        // The next run starts clean.
        expect(await rig.service.backUpNow(), isTrue);
        expect(rig.phase, BackupPhase.idle);
      });
    }

    testWidgets('reconnecting gets a token and backs up after the pause', (tester) async {
      final rig = _Rig(token: null);
      await rig.service.setEnabled(true);
      expect(await rig.service.reconnect(), DriveConnectResult.connected);
      expect(rig.phase, BackupPhase.idle);
      await tester.pump(const Duration(seconds: 21));
      expect(rig.drive.names, contains('nutrition-backup.json'));
    });
  });

  // testWidgets runs these on a fake clock, so the 20 second wait is instant.
  group('debounce', () {
    int uploads(_Rig rig) => rig.drive.calls.where((c) => c.startsWith('upload')).length;

    testWidgets('changes are backed up once, 20 seconds after the last one', (tester) async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      await tester.pump(const Duration(seconds: 21));
      final afterEnable = uploads(rig);
      expect(afterEnable, 2, reason: 'turning it on backs up once: latest and dated copy');

      rig.service.noteChange();
      await tester.pump(const Duration(seconds: 15));
      rig.service.noteChange();
      await tester.pump(const Duration(seconds: 15));
      expect(uploads(rig), afterEnable, reason: 'the second change restarted the wait');
      await tester.pump(const Duration(seconds: 6));
      expect(uploads(rig), afterEnable + 2);
    });

    testWidgets('a change while off schedules nothing', (tester) async {
      final rig = _Rig();
      rig.service.noteChange();
      await tester.pump(const Duration(minutes: 1));
      expect(rig.drive.calls, isEmpty);
    });

    testWidgets('turning the switch off cancels a waiting backup', (tester) async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      await rig.service.setEnabled(false);
      await tester.pump(const Duration(minutes: 1));
      expect(rig.drive.calls, isEmpty);
    });

    testWidgets('a change during a run is backed up by a run of its own', (tester) async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      rig.drive.gate = Completer<void>();
      final run = rig.service.backUpNow();
      await tester.pump();
      rig.source.meals.add(sampleMeal('2'));
      rig.service.noteChange();
      rig.drive.gate!.complete();
      rig.drive.gate = null;
      expect(await run, isTrue);
      await tester.pump(const Duration(seconds: 21));
      expect(rig.latest().meals, hasLength(2));
    });
  });

  group('deleted records', () {
    test('a deletion is listed in the next backup and then forgotten locally', () async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      await rig.service.noteDeleted(BackupCollection.meals, 'owner1_meal_9');
      await rig.service.backUpNow();
      expect(rig.latest().deleted.single.id, 'owner1_meal_9');
      expect(await rig.tombstones.pending(sampleOwner), isEmpty);
    });

    test('deletions in the previous backup are carried forward', () async {
      final rig = _Rig();
      rig.drive.put(
        'nutrition-backup.json',
        BackupCodec.encode(
          sampleSnapshot(
            deleted: const [
              BackupTombstone(
                collection: BackupCollection.meals,
                id: 'owner1_meal_old',
                deletedAtUtc: '2026-12-01T00:00:00.000Z',
              ),
            ],
          ),
        ),
      );
      await rig.service.setEnabled(true);
      await rig.service.noteDeleted(BackupCollection.meals, 'owner1_meal_new');
      await rig.service.backUpNow();
      expect(rig.latest().deleted.map((t) => t.id), ['owner1_meal_old', 'owner1_meal_new']);
      // And again on the run after. The list in Drive is read again every
      // time, because another phone may have added to it.
      await rig.service.backUpNow();
      expect(rig.latest().deleted.map((t) => t.id), ['owner1_meal_old', 'owner1_meal_new']);
      expect(rig.drive.calls.where((c) => c.startsWith('download')), hasLength(2));
    });

    test('a deletion made while backup is off is still remembered', () async {
      final rig = _Rig();
      await rig.service.noteDeleted(BackupCollection.meals, 'owner1_meal_9');
      expect((await rig.tombstones.pending(sampleOwner)).single.id, 'owner1_meal_9');
      expect(rig.drive.calls, isEmpty);
    });

    test('a previous backup that cannot be downloaded stops the run', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', BackupCodec.encode(sampleSnapshot()));
      await rig.service.setEnabled(true);
      rig.drive.failNext['download'] = DriveFailure.offline;
      expect(await rig.service.backUpNow(), isFalse);
      expect(rig.drive.calls.where((c) => c.startsWith('upload')), isEmpty);
    });

    test('a damaged previous backup is replaced', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', 'not a backup');
      await rig.service.setEnabled(true);
      expect(await rig.service.backUpNow(), isTrue);
      expect(rig.latest().meals, hasLength(1));
    });
  });

  group('signing out', () {
    test('part-way through a backup: nothing more is written', () async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      rig.drive.gate = Completer<void>();
      final run = rig.service.backUpNow();
      await Future<void>.delayed(Duration.zero);
      expect(rig.phase, BackupPhase.backingUp);

      // Sign out while the first Drive call is still in the air.
      rig.source.ownerId = null;
      rig.session.switchAccount(null);
      rig.service.accountChanged();
      rig.drive.gate!.complete();

      expect(await run, isFalse);
      expect(rig.drive.calls.where((c) => c.startsWith('upload')), isEmpty);
      expect(rig.drive.files, isEmpty);
      expect(rig.phase, BackupPhase.signedOut);
    });

    test('the next account starts with no token and no backup time', () async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      await rig.service.backUpNow();
      rig.source.ownerId = 'owner2';
      rig.session.switchAccount('owner2');
      rig.service.accountChanged();
      expect(rig.auth.accessToken, isNull);
      expect(rig.phase, BackupPhase.needsReconnect);
      expect(rig.service.status.value.lastBackupAt, isNull);
      expect(await rig.service.backUpNow(), isFalse);
      expect(rig.drive.tokens.toSet(), {'token-1'});
    });
  });

  group('before the records have loaded', () {
    test('a full backup in Drive is not replaced with less', () async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      expect(await rig.service.backUpNow(), isTrue);
      rig.drive.calls.clear();

      rig.source
        ..meals.clear()
        ..hasAllRecords = false;
      expect(await rig.service.backUpNow(), isFalse);
      expect(rig.phase, BackupPhase.waitingForRecords);
      expect(rig.drive.calls, isEmpty);
      expect(rig.latest().meals, hasLength(1));
    });

    testWidgets('the waiting backup runs once they arrive', (tester) async {
      final rig = _Rig();
      rig.source.hasAllRecords = false;
      await rig.service.setEnabled(true);
      await tester.pump(const Duration(seconds: 21));
      expect(rig.drive.files, isEmpty);

      rig.source.hasAllRecords = true;
      rig.service.recordsLoaded();
      await tester.pump(const Duration(seconds: 21));
      await tester.pump();
      expect(rig.latest().meals, hasLength(1));
      expect(rig.phase, BackupPhase.idle);
    });

    testWidgets('their arrival alone does not start a backup', (tester) async {
      final rig = _Rig();
      await rig.service.setEnabled(true);
      await rig.service.backUpNow();
      rig.drive.calls.clear();
      rig.service.recordsLoaded();
      await tester.pump(const Duration(minutes: 1));
      expect(rig.drive.calls, isEmpty);
    });
  });
}
