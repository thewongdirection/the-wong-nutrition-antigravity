import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/drive_session.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/backup/tombstone_log.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';

import 'support.dart';

class _Rig {
  _Rig({String? token = 'token-1', FakeSource? source})
    : auth = FakeDriveAuth(),
      source = source ?? FakeSource() {
    session = DriveSession(auth: auth, client: drive)..switchAccount(this.source.ownerId);
    if (token != null) auth.acceptToken(token);
    settings = DeviceSettings(MemorySettingsStore());
    tombstones = TombstoneLog(settings);
    service = RestoreService(
      session: session,
      source: this.source,
      settings: settings,
      tombstones: tombstones,
    );
  }

  final FakeDriveAuth auth;
  final FakeSource source;
  final FakeDrive drive = FakeDrive();
  late final DriveSession session;
  late final DeviceSettings settings;
  late final TombstoneLog tombstones;
  late final RestoreService service;

  void signInAs(String? ownerId, {String? token}) {
    source.ownerId = ownerId;
    session.switchAccount(ownerId);
    service.accountChanged();
    if (token != null) auth.acceptToken(token);
  }
}

String _backup({int meals = 3}) => BackupCodec.encode(
  sampleSnapshot(
    meals: [for (var i = 1; i <= meals; i++) sampleMeal('$i')],
    hydration: [sampleWater('2026-12-20', 750)],
    savedFoods: [sampleFood('1')],
  ),
);

void main() {
  group('findOffer', () {
    test('with no folder there is no backup, and none is created', () async {
      final rig = _Rig();
      final offer = await rig.service.findOffer();
      expect(offer.kind, RestoreOfferKind.noBackup);
      expect(rig.drive.folderId, isNull);
      expect(rig.drive.calls, ['folder find']);
    });

    test('an empty folder has no backup', () async {
      final rig = _Rig();
      rig.drive.folderId = 'folder1';
      expect((await rig.service.findOffer()).kind, RestoreOfferKind.noBackup);
    });

    test('a backup with records the account lacks is offered', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      final offer = await rig.service.findOffer();
      expect(offer.kind, RestoreOfferKind.available);
      expect(offer.plan!.meals, hasLength(3));
      expect(offer.plan!.total, 5);
      expect(offer.latestWasUnreadable, isFalse);
      expect(offer.copyDateKey, isNull);
      expect(rig.source.writes, isEmpty, reason: 'looking changes nothing');
    });

    test('a backup the account already has in full is up to date', () async {
      final rig = _Rig(
        source: FakeSource(
          meals: [for (var i = 1; i <= 3; i++) sampleMeal('$i')],
          hydration: [sampleWater('2026-12-20', 750)],
          savedFoods: [sampleFood('1')],
        ),
      );
      rig.drive.put('nutrition-backup.json', _backup());
      expect((await rig.service.findOffer()).kind, RestoreOfferKind.upToDate);
    });

    test('without a token it asks to reconnect and calls nothing', () async {
      final rig = _Rig(token: null);
      expect((await rig.service.findOffer()).kind, RestoreOfferKind.needsReconnect);
      expect(rig.drive.calls, isEmpty);
    });

    test('a refused token asks to reconnect', () async {
      final rig = _Rig();
      rig.drive.failNext['folder'] = DriveFailure.unauthorized;
      expect((await rig.service.findOffer()).kind, RestoreOfferKind.needsReconnect);
      expect(rig.auth.accessToken, isNull);
    });

    test('a Drive failure is reported, not mistaken for a damaged backup', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      rig.drive.failNext['download'] = DriveFailure.offline;
      final offer = await rig.service.findOffer();
      expect(offer.kind, RestoreOfferKind.failed);
      expect(offer.failure, DriveFailure.offline);
    });

    test('signed out, or with no Google sign-in, it is unavailable', () async {
      final rig = _Rig(source: FakeSource()..ownerId = null);
      expect((await rig.service.findOffer()).kind, RestoreOfferKind.unavailable);
    });

    test('records deleted on this device are left out of the plan', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      await rig.tombstones.add(sampleOwner, BackupCollection.meals, 'owner1_meal_2');
      final offer = await rig.service.findOffer();
      expect(offer.plan!.meals.map((m) => m.id), ['owner1_meal_1', 'owner1_meal_3']);
    });
  });

  group('a damaged backup', () {
    test('falls back to the newest dated copy that can be read', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', '{"schemaVersion":1,"trunc');
      rig.drive.put('nutrition-backup-2026-12-22.json', _backup(meals: 1));
      rig.drive.put('nutrition-backup-2026-12-23.json', _backup(meals: 2));
      final offer = await rig.service.findOffer();
      expect(offer.kind, RestoreOfferKind.available);
      expect(offer.latestWasUnreadable, isTrue);
      expect(offer.copyDateKey, '2026-12-23');
      expect(offer.plan!.meals, hasLength(2));
    });

    test('skips damaged dated copies too', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', 'x');
      rig.drive.put('nutrition-backup-2026-12-23.json', 'y');
      rig.drive.put('nutrition-backup-2026-12-22.json', _backup(meals: 1));
      final offer = await rig.service.findOffer();
      expect(offer.copyDateKey, '2026-12-22');
      expect(offer.latestWasUnreadable, isTrue);
    });

    test('with no readable copy nothing is offered and nothing changes', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', 'x');
      rig.drive.put('nutrition-backup-2026-12-23.json', 'y');
      final offer = await rig.service.findOffer();
      expect(offer.kind, RestoreOfferKind.unreadable);
      expect(offer.plan, isNull);
      expect(rig.source.writes, isEmpty);
    });

    test('a file whose checksum does not match counts as damaged', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup().replaceFirst('Chicken Rice', 'Chicken Race'));
      expect((await rig.service.findOffer()).kind, RestoreOfferKind.unreadable);
    });
  });

  group('restore', () {
    test('writes exactly the planned records and reports progress', () async {
      final rig = _Rig(source: FakeSource(meals: [sampleMeal('1')]));
      rig.drive.put('nutrition-backup.json', _backup());
      final offer = await rig.service.findOffer();
      final progress = <String>[];
      final outcome = await rig.service.restore(
        offer,
        onProgress: (written, total) => progress.add('$written/$total'),
      );
      expect(outcome.end, RestoreEnd.completed);
      expect(outcome.written, 4);
      expect(outcome.total, 4);
      expect(rig.source.writes, [
        'food owner1_food_1',
        'water 2026-12-20',
        'meal owner1_meal_2',
        'meal owner1_meal_3',
      ]);
      expect(progress, ['1/4', '2/4', '3/4', '4/4']);
    });

    test('a failed write stops it and says how many were written', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      rig.source.failOnWrite = 3;
      final outcome = await rig.service.restore(await rig.service.findOffer());
      expect(outcome.end, RestoreEnd.failed);
      expect(outcome.written, 2);
      expect(outcome.total, 5);
    });

    test('running it again continues without writing anything twice', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      final offer = await rig.service.findOffer();
      rig.source.failOnWrite = 3;
      await rig.service.restore(offer);
      final second = await rig.service.restore(offer);
      expect(second.end, RestoreEnd.completed);
      expect(second.written, 3);
      expect(rig.source.writes.toSet(), hasLength(rig.source.writes.length));
      expect(rig.source.meals, hasLength(3));

      final third = await rig.service.restore(offer);
      expect(third.written, 0);
      expect(third.total, 0);
    });

    test('signing out part-way cancels it: no write after the sign-out', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      final offer = await rig.service.findOffer();
      rig.source.beforeWrite = (number) {
        if (number == 3) rig.signInAs(null);
      };
      final outcome = await rig.service.restore(offer);
      expect(outcome.end, RestoreEnd.cancelled);
      expect(outcome.written, 2);
      expect(rig.source.writes, hasLength(2));
    });

    test('an offer made for one account writes nothing into another', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      final offer = await rig.service.findOffer();
      rig.signInAs('owner2', token: 'token-b');
      final outcome = await rig.service.restore(offer);
      expect(outcome.written, 0);
      expect(rig.source.writes, isEmpty);
    });
  });

  group('after sign-in', () {
    test('an available backup becomes the pending offer', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      await rig.service.checkAfterSignIn();
      expect(rig.service.pendingOffer.value?.kind, RestoreOfferKind.available);
    });

    test('nothing is offered when there is nothing to restore or no token', () async {
      final empty = _Rig();
      await empty.service.checkAfterSignIn();
      expect(empty.service.pendingOffer.value, isNull);

      final noToken = _Rig(token: null);
      noToken.drive.put('nutrition-backup.json', _backup());
      await noToken.service.checkAfterSignIn();
      expect(noToken.service.pendingOffer.value, isNull);
      expect(noToken.drive.calls, isEmpty);
    });

    test('"Not now" is remembered until the backup changes', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      await rig.service.checkAfterSignIn();
      await rig.service.dismiss(rig.service.pendingOffer.value!);
      rig.service.clearPendingOffer();

      await rig.service.checkAfterSignIn();
      expect(rig.service.pendingOffer.value, isNull, reason: 'same backup, already answered');

      rig.drive.files[rig.drive.idOf('nutrition-backup.json')!] = (
        name: 'nutrition-backup.json',
        content: _backup(meals: 4),
      );
      await rig.service.checkAfterSignIn();
      expect(rig.service.pendingOffer.value, isNotNull, reason: 'the backup changed');
    });

    test('asking on demand still finds a backup that was answered "Not now"', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      await rig.service.dismiss(await rig.service.findOffer());
      expect((await rig.service.findOffer()).kind, RestoreOfferKind.available);
    });

    test('a second account sees neither the first one\'s offer nor its answer', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      await rig.service.checkAfterSignIn();
      final first = rig.service.pendingOffer.value!;
      await rig.service.dismiss(first);

      rig.signInAs('owner2', token: 'token-b');
      expect(rig.service.pendingOffer.value, isNull);
      expect(await rig.settings.dismissedRestoreChecksum('owner2'), '');
      expect(rig.auth.accessToken, 'token-b');
    });

    test('an offer found for an account that has since signed out is dropped', () async {
      final rig = _Rig();
      rig.drive.put('nutrition-backup.json', _backup());
      final check = rig.service.checkAfterSignIn();
      rig.signInAs(null);
      await check;
      expect(rig.service.pendingOffer.value, isNull);
    });
  });
}
