// Settings kept once per account on the device, and the deletions the
// device remembers. Sample data only.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/tombstone_log.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';

BackupTombstone _gone(String id, {String at = '2026-12-20T00:00:00.000Z'}) =>
    BackupTombstone(collection: BackupCollection.meals, id: id, deletedAtUtc: at);

void main() {
  group('PerAccount', () {
    test('each account reads its own value and nothing else', () {
      var raw = PerAccount.write(null, 'a', 'first');
      raw = PerAccount.write(raw, 'b', 'second');
      expect(PerAccount.read(raw, 'a'), 'first');
      expect(PerAccount.read(raw, 'b'), 'second');
      expect(PerAccount.read(raw, 'c'), isNull);
    });

    test('writing again replaces that account only', () {
      var raw = PerAccount.write(null, 'a', 1);
      raw = PerAccount.write(raw, 'b', 2);
      raw = PerAccount.write(raw, 'a', 3);
      expect(PerAccount.read(raw, 'a'), 3);
      expect(PerAccount.read(raw, 'b'), 2);
    });

    test('a value saved in the earlier single-account form is read and carried over', () {
      const earlier = '{"owner":"a","value":"kept"}';
      expect(PerAccount.read(earlier, 'a'), 'kept');
      expect(PerAccount.read(earlier, 'b'), isNull);
      final raw = PerAccount.write(earlier, 'b', 'new');
      expect(PerAccount.read(raw, 'a'), 'kept');
      expect(PerAccount.read(raw, 'b'), 'new');
    });

    test('text that cannot be read counts as nothing saved', () {
      for (final raw in [null, '', 'not json', '[]', '"text"', '{"accounts":7}', '{"owner":3}']) {
        expect(PerAccount.read(raw, 'a'), isNull, reason: '$raw');
        expect(PerAccount.read(PerAccount.write(raw, 'a', 'x'), 'a'), 'x', reason: '$raw');
      }
    });

    test('only the accounts written most recently are kept', () {
      String? raw;
      for (var i = 0; i < PerAccount.maxAccounts + 2; i++) {
        raw = PerAccount.write(raw, 'account$i', i);
      }
      // The first account is used again, so it is not the oldest any more.
      raw = PerAccount.write(raw, 'account2', 'again');
      final kept = (jsonDecode(raw) as Map)['accounts'] as Map;
      expect(kept, hasLength(PerAccount.maxAccounts));
      expect(PerAccount.read(raw, 'account0'), isNull);
      expect(PerAccount.read(raw, 'account1'), isNull);
      expect(PerAccount.read(raw, 'account2'), 'again');
      expect(PerAccount.read(raw, 'account${PerAccount.maxAccounts + 1}'), PerAccount.maxAccounts + 1);
    });
  });

  group('DeviceSettings, per account', () {
    late MemorySettingsStore store;
    late DeviceSettings settings;

    setUp(() {
      store = MemorySettingsStore();
      settings = DeviceSettings(store);
    });

    test('two accounts answering "Not now" at once both keep their answer', () async {
      await Future.wait([
        settings.setDismissedRestoreChecksum('a', 'aaaa1111'),
        settings.setDismissedRestoreChecksum('b', 'bbbb2222'),
      ]);
      expect(await settings.dismissedRestoreChecksum('a'), 'aaaa1111');
      expect(await settings.dismissedRestoreChecksum('b'), 'bbbb2222');
    });

    test('pending and backed-up deletions are kept apart, per account', () async {
      await settings.setTombstones('a', pending: [_gone('a_meal_1')], backedUp: [_gone('a_meal_0')]);
      await settings.setTombstones('b', pending: [_gone('b_meal_1')], backedUp: const []);
      final a = await settings.tombstones('a');
      expect([for (final t in a.pending) t.id], ['a_meal_1']);
      expect([for (final t in a.backedUp) t.id], ['a_meal_0']);
      expect([for (final t in await settings.pendingTombstones('b')) t.id], ['b_meal_1']);
      expect((await settings.tombstones('c')).pending, isEmpty);
    });

    test('a pending list saved by an earlier version is still read', () async {
      await store.write(
        DeviceSettings.tombstonesKey,
        jsonEncode({
          'owner': 'a',
          'value': [_gone('a_meal_1').toMap()],
        }),
      );
      final saved = await settings.tombstones('a');
      expect([for (final t in saved.pending) t.id], ['a_meal_1']);
      expect(saved.backedUp, isEmpty);
    });

    test('each list keeps its newest ${BackupSnapshot.maxTombstones}', () async {
      final many = [for (var i = 0; i < BackupSnapshot.maxTombstones + 5; i++) _gone('a_meal_$i')];
      await settings.setTombstones('a', pending: many, backedUp: many);
      final saved = await settings.tombstones('a');
      expect(saved.pending, hasLength(BackupSnapshot.maxTombstones));
      expect(saved.pending.first.id, 'a_meal_5');
      expect(saved.backedUp, hasLength(BackupSnapshot.maxTombstones));
    });

    test('the changes waiting for Health Connect are per account and bounded', () async {
      await settings.setHealthQueue('a', ['meal/a_meal_1', 'water/2026-12-24']);
      await settings.setHealthQueue('b', [
        for (var i = 0; i < DeviceSettings.maxHealthQueue + 3; i++) 'meal/b_meal_$i',
      ]);
      expect(await settings.healthQueue('a'), ['meal/a_meal_1', 'water/2026-12-24']);
      final b = await settings.healthQueue('b');
      expect(b, hasLength(DeviceSettings.maxHealthQueue));
      expect(b.first, 'meal/b_meal_3');
      expect(await settings.healthQueue('c'), isEmpty);
    });

    test('a damaged waiting list reads as empty', () async {
      await store.write(DeviceSettings.healthQueueKey, '{"accounts":{"a":[1,"",null,"meal/a_meal_1"]}}');
      expect(await settings.healthQueue('a'), ['meal/a_meal_1']);
      await store.write(DeviceSettings.healthQueueKey, 'not json');
      expect(await settings.healthQueue('a'), isEmpty);
    });

    test('water versions belong to the device; the newest days are kept', () async {
      expect(await settings.waterVersions(), isEmpty);
      await settings.setWaterVersions({
        for (var day = 1; day <= 28; day++) '2026-02-${day.toString().padLeft(2, '0')}': day,
        for (var day = 1; day <= 31; day++) '2026-03-${day.toString().padLeft(2, '0')}': 100 + day,
        for (var day = 1; day <= 5; day++) '2026-04-0$day': 200 + day,
      });
      final saved = await settings.waterVersions();
      expect(saved, hasLength(DeviceSettings.maxWaterVersionDays));
      expect(saved.containsKey('2026-02-04'), isFalse);
      expect(saved['2026-02-05'], 5);
      expect(saved['2026-04-05'], 205);
    });

    test('damaged water versions read as none', () async {
      await store.write(DeviceSettings.waterVersionsKey, '{"2026-12-24":"x","bad":3,"2026-12-23":7}');
      expect(await settings.waterVersions(), {'2026-12-23': 7});
      await store.write(DeviceSettings.waterVersionsKey, '{broken');
      expect(await settings.waterVersions(), isEmpty);
    });
  });

  group('TombstoneLog, after a backup', () {
    test('a backed-up deletion is no longer pending and is still known', () async {
      final store = MemorySettingsStore();
      final log = TombstoneLog(DeviceSettings(store), clock: () => DateTime.utc(2026, 12, 24));
      await log.add('a', BackupCollection.meals, 'a_meal_1');
      await log.markBackedUp('a', await log.pending('a'));
      expect(await log.pending('a'), isEmpty);
      expect([for (final t in await log.known('a')) t.id], ['a_meal_1']);

      // After a restart too.
      final restarted = TombstoneLog(DeviceSettings(store));
      expect(await restarted.pending('a'), isEmpty);
      expect([for (final t in await restarted.known('a')) t.id], ['a_meal_1']);
      expect(await restarted.known('b'), isEmpty);
    });

    test('deletions another phone put in the backup become known here', () async {
      final log = TombstoneLog(DeviceSettings(MemorySettingsStore()));
      await log.add('a', BackupCollection.meals, 'a_meal_mine');
      final mine = await log.pending('a');
      await log.markBackedUp('a', [_gone('a_meal_theirs'), ...mine]);
      expect([for (final t in await log.known('a')) t.id]..sort(), ['a_meal_mine', 'a_meal_theirs']);
    });

    test('a record deleted again after the backup stays pending', () async {
      var now = DateTime.utc(2026, 12, 24);
      final log = TombstoneLog(DeviceSettings(MemorySettingsStore()), clock: () => now);
      await log.add('a', BackupCollection.meals, 'a_meal_1');
      final inBackup = await log.pending('a');
      now = DateTime.utc(2026, 12, 25);
      await log.add('a', BackupCollection.meals, 'a_meal_1');
      await log.markBackedUp('a', inBackup);
      expect((await log.pending('a')).single.deletedAtUtc, '2026-12-25T00:00:00.000Z');
      expect(await log.known('a'), hasLength(1));
    });

    test('a backup that changes nothing writes nothing to the device', () async {
      final store = _CountingStore();
      final log = TombstoneLog(DeviceSettings(store));
      await log.add('a', BackupCollection.meals, 'a_meal_1');
      final listed = await log.pending('a');
      await log.markBackedUp('a', listed);
      final writes = store.writes;
      await log.markBackedUp('a', listed);
      await log.markBackedUp('a', const []);
      expect(store.writes, writes);
    });

    test('more than 500 deletions between backups are all remembered', () async {
      final store = MemorySettingsStore();
      final log = TombstoneLog(DeviceSettings(store));
      for (var i = 0; i < 520; i++) {
        await log.add('a', BackupCollection.meals, 'a_meal_$i');
      }
      expect(await TombstoneLog(DeviceSettings(store)).pending('a'), hasLength(520));
    });
  });
}

class _CountingStore extends MemorySettingsStore {
  int writes = 0;

  @override
  Future<void> write(String key, String value) {
    writes++;
    return super.write(key, value);
  }
}
