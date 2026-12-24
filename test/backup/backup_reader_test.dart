// Which backup file is read, and which copy of a file is kept, when Drive
// holds damaged files or two files of one name. Sample data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_reader.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/drive_session.dart';

import 'support.dart';

const _latest = 'nutrition-backup.json';

String _dated(String day) => 'nutrition-backup-$day.json';

BackupTombstone _gone(String suffix) => BackupTombstone(
      collection: BackupCollection.meals,
      id: 'owner1_meal_$suffix',
      deletedAtUtc: '2026-12-20T00:00:00.000Z',
    );

String _backup({List<String> gone = const [], String createdAt = '2026-12-24T06:00:00.000Z'}) =>
    BackupCodec.encode(
      sampleSnapshot(
        meals: [sampleMeal('1')],
        deleted: [for (final suffix in gone) _gone(suffix)],
        createdAtUtc: createdAt,
      ),
    );

class _Rig {
  _Rig() {
    session = DriveSession(auth: FakeDriveAuth(token: 'token-1'), client: drive)
      ..switchAccount(sampleOwner);
    (session.auth as FakeDriveAuth).acceptToken('token-1');
  }

  final FakeDrive drive = FakeDrive();
  late final DriveSession session;
  bool stale = false;

  Future<BackupRead> read() async {
    final listed = await drive.listBackups('token-1', 'folder1');
    drive.calls.clear();
    return BackupReader(session).newestReadable(BackupFiles(listed.value!), isStale: () => stale);
  }
}

void main() {
  group('BackupFiles', () {
    DriveBackupFile file(String id, String name) => DriveBackupFile(id: id, name: name);

    test('sorts the copies the same way whatever order Drive lists them in', () {
      final listed = [
        file('f9', _dated('2026-12-22')),
        file('f3', _latest),
        file('f7', _dated('2026-12-24')),
        file('f1', _latest),
        file('f5', _dated('2026-12-24')),
        file('f2', 'notes.txt'),
      ];
      for (final order in [listed, listed.reversed.toList()]) {
        final files = BackupFiles(order);
        expect([for (final f in files.latest) f.id], ['f1', 'f3']);
        expect([for (final f in files.dated) f.id], ['f5', 'f7', 'f9']);
        expect([for (final f in files.datedNamed(_dated('2026-12-24'))) f.id], ['f5', 'f7']);
      }
    });

    test('knows when a name is there twice', () {
      final today = _dated('2026-12-24');
      expect(BackupFiles([file('a', _latest), file('b', today)]).hasDuplicateOf(today), isFalse);
      expect(BackupFiles([file('a', _latest), file('b', _latest)]).hasDuplicateOf(today), isTrue);
      expect(BackupFiles([file('a', today), file('b', today)]).hasDuplicateOf(today), isTrue);
      // Two copies of another day are not this run's concern.
      final other = _dated('2026-12-20');
      expect(BackupFiles([file('a', other), file('b', other)]).hasDuplicateOf(today), isFalse);
      expect(BackupFiles(const []).isEmpty, isTrue);
    });
  });

  group('BackupReader', () {
    test('reads the latest backup and does not touch the dated copies', () async {
      final rig = _Rig();
      rig.drive
        ..put(_latest, _backup(gone: ['a']))
        ..put(_dated('2026-12-23'), _backup());
      final read = await rig.read();
      expect(read.backup, isNotNull);
      expect(read.copyDateKey, isNull);
      expect(read.sawUnreadable, isFalse);
      expect([for (final t in read.deleted) t.id], ['owner1_meal_a']);
      expect(rig.drive.calls, ['download $_latest']);
    });

    test('of two latest files the newer is the backup, and both deletion lists count', () async {
      final rig = _Rig();
      rig.drive
        ..put(_latest, _backup(gone: ['a'], createdAt: '2026-12-24T06:00:00.000Z'))
        ..put(_latest, _backup(gone: ['b'], createdAt: '2026-12-24T07:00:00.000Z'));
      final read = await rig.read();
      expect(read.backup!.createdAtUtc, '2026-12-24T07:00:00.000Z');
      expect([for (final t in read.deleted) t.id]..sort(), ['owner1_meal_a', 'owner1_meal_b']);
    });

    test('one damaged copy of the latest does not hide the good one', () async {
      final rig = _Rig();
      rig.drive
        ..put(_latest, '{"damaged":')
        ..put(_latest, _backup(gone: ['b']));
      final read = await rig.read();
      expect(read.backup, isNotNull);
      expect(read.sawUnreadable, isFalse, reason: 'the latest backup itself was read');
    });

    for (final entry in {
      'damaged': '{"damaged":',
      'too large': ' ' * (BackupCodec.maxBytes + 1),
    }.entries) {
      test('a ${entry.key} latest file falls back to the newest good dated copy', () async {
        final rig = _Rig();
        rig.drive
          ..put(_latest, entry.value)
          ..put(_dated('2026-12-22'), _backup(gone: ['old']))
          ..put(_dated('2026-12-24'), '')
          ..put(_dated('2026-12-23'), _backup(gone: ['a']));
        final read = await rig.read();
        expect(read.copyDateKey, '2026-12-23');
        expect(read.sawUnreadable, isTrue);
        expect([for (final t in read.deleted) t.id], ['owner1_meal_a']);
        expect(rig.drive.calls.last, 'download ${_dated('2026-12-23')}');
      });
    }

    test('a latest file that has gone falls back without being called damaged', () async {
      final rig = _Rig();
      rig.drive
        ..put(_latest, _backup())
        ..put(_dated('2026-12-23'), _backup(gone: ['a']));
      rig.drive.failNext['download'] = DriveFailure.notFound;
      final read = await rig.read();
      expect(read.copyDateKey, '2026-12-23');
      expect(read.sawUnreadable, isFalse);
    });

    test('nothing readable: no backup, and whether anything was damaged', () async {
      final damaged = _Rig();
      damaged.drive.put(_latest, 'not a backup');
      final read = await damaged.read();
      expect(read.backup, isNull);
      expect(read.sawUnreadable, isTrue);
      expect(read.failure, isNull);

      final empty = await _Rig().read();
      expect(empty.backup, isNull);
      expect(empty.sawUnreadable, isFalse);
    });

    test('a download that fails stops the read: nothing is known', () async {
      for (final failure in [DriveFailure.offline, DriveFailure.server, DriveFailure.forbidden]) {
        final rig = _Rig();
        rig.drive
          ..put(_latest, _backup(gone: ['a']))
          ..put(_dated('2026-12-23'), _backup(gone: ['a']));
        rig.drive.failNext['download'] = failure;
        final read = await rig.read();
        expect(read.failure, failure);
        expect(read.backup, isNull);
        expect(read.deleted, isEmpty);
        expect(rig.drive.calls, hasLength(1), reason: 'no further request');
      }
    });

    test('asks Drive for nothing more once the account has changed', () async {
      final rig = _Rig();
      rig.drive
        ..put(_latest, 'not a backup')
        ..put(_dated('2026-12-23'), _backup());
      rig.stale = true;
      final read = await rig.read();
      expect(read.backup, isNull);
      expect(rig.drive.calls, hasLength(1));
    });
  });
}
