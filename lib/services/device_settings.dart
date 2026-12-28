import 'dart:convert';

import 'backup/backup_snapshot.dart';
import 'local_settings_store.dart';

/// The deletions one account made on this device.
typedef DeviceTombstones = ({
  /// Not in any backup yet, oldest first.
  List<BackupTombstone> pending,

  /// Already in a backup, kept so that restoring an older copy cannot
  /// bring the record back.
  List<BackupTombstone> backedUp,
});

/// The app's device-local settings, read and written through a
/// [LocalSettingsStore]. The two switches and the water versions belong to
/// the device. The restore answer, the past-data choice, the deletions, the
/// changes waiting for Health Connect and the burned calories are kept for
/// each account that used the device, side by side.
class DeviceSettings {
  DeviceSettings(this._store);

  static const String healthWriteKey = 'health_write_enabled';
  static const String driveBackupKey = 'drive_backup_enabled';
  static const String dismissedRestoreKey = 'restore_dismissed';
  static const String tombstonesKey = 'pending_tombstones';
  static const String burnedKey = 'burned_by_day';
  static const String healthQueueKey = 'health_write_queue';
  static const String waterVersionsKey = 'health_water_versions';
  static const String pastDataChoiceKey = 'past_data_choice';
  static const String resetSafetyCopyKey = 'reset_safety_copy';

  /// How many changes may wait for Health Connect, per account.
  static const int maxHealthQueue = 500;

  /// How many days of water versions are kept.
  static const int maxWaterVersionDays = 60;

  static final RegExp _dateKey = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  final LocalSettingsStore _store;

  Future<bool> healthWriteEnabled() async =>
      await _store.read(healthWriteKey) == 'true';

  Future<void> setHealthWriteEnabled(bool enabled) =>
      _store.write(healthWriteKey, '$enabled');

  Future<bool> driveBackupEnabled() async =>
      await _store.read(driveBackupKey) == 'true';

  Future<void> setDriveBackupEnabled(bool enabled) =>
      _store.write(driveBackupKey, '$enabled');

  /// The checksum of the backup [ownerId] answered "Not now" to, or ''.
  Future<String> dismissedRestoreChecksum(String ownerId) async {
    final saved = PerAccount.read(await _store.read(dismissedRestoreKey), ownerId);
    return saved is String ? saved : '';
  }

  Future<void> setDismissedRestoreChecksum(String ownerId, String checksum) =>
      _writeForAccount(dismissedRestoreKey, ownerId, checksum);

  /// What [ownerId] chose on this device when asked about past data in the
  /// Google account, or '' when no choice has been made here.
  Future<String> pastDataChoice(String ownerId) async {
    final saved = PerAccount.read(await _store.read(pastDataChoiceKey), ownerId);
    return saved is String ? saved : '';
  }

  Future<void> setPastDataChoice(String ownerId, String choice) =>
      _writeForAccount(pastDataChoiceKey, ownerId, choice);

  /// The file name of the safety copy saved by a "Start fresh" of
  /// [ownerId]'s that has not finished, or '' when there is none.
  Future<String> resetSafetyCopy(String ownerId) async {
    final saved = PerAccount.read(await _store.read(resetSafetyCopyKey), ownerId);
    return saved is String ? saved : '';
  }

  Future<void> setResetSafetyCopy(String ownerId, String fileName) =>
      _writeForAccount(resetSafetyCopyKey, ownerId, fileName);

  /// Deletions made by [ownerId] on this device that no backup holds yet,
  /// oldest first.
  Future<List<BackupTombstone>> pendingTombstones(String ownerId) async =>
      (await tombstones(ownerId)).pending;

  /// Every deletion [ownerId] made on this device that is still remembered.
  Future<DeviceTombstones> tombstones(String ownerId) async {
    final saved = PerAccount.read(await _store.read(tombstonesKey), ownerId);
    // Before backed-up deletions were kept, the value was the pending list.
    if (saved is List) return (pending: _tombstones(saved), backedUp: const <BackupTombstone>[]);
    if (saved is! Map) return (pending: const <BackupTombstone>[], backedUp: const <BackupTombstone>[]);
    return (pending: _tombstones(saved['pending']), backedUp: _tombstones(saved['backedUp']));
  }

  /// Saves both lists, each cut to its newest
  /// [BackupSnapshot.maxTombstones].
  Future<void> setTombstones(
    String ownerId, {
    required List<BackupTombstone> pending,
    required List<BackupTombstone> backedUp,
  }) =>
      _writeForAccount(tombstonesKey, ownerId, {
        'pending': [for (final t in _newest(pending)) t.toMap()],
        'backedUp': [for (final t in _newest(backedUp)) t.toMap()],
      });

  /// The records of [ownerId] whose last change Health Connect has not
  /// accepted yet, oldest first. Each entry names a record; none holds
  /// what the record says.
  Future<List<String>> healthQueue(String ownerId) async {
    final saved = PerAccount.read(await _store.read(healthQueueKey), ownerId);
    if (saved is! List) return const [];
    return [
      for (final item in saved)
        if (item is String && item.isNotEmpty && item.length <= 300) item,
    ];
  }

  Future<void> setHealthQueue(String ownerId, List<String> queue) => _writeForAccount(
        healthQueueKey,
        ownerId,
        queue.length > maxHealthQueue ? queue.sublist(queue.length - maxHealthQueue) : queue,
      );

  /// The last version written to Health Connect for each day's water
  /// record. Health Connect keeps one record per day for the whole phone,
  /// so these belong to the device, not to an account.
  Future<Map<String, int>> waterVersions() async {
    final Object? saved;
    try {
      saved = jsonDecode(await _store.read(waterVersionsKey) ?? 'null');
    } on FormatException {
      return const {};
    }
    if (saved is! Map) return const {};
    return {
      for (final entry in saved.entries)
        if (entry.key case final String day when _dateKey.hasMatch(day))
          if (entry.value case final int version) day: version,
    };
  }

  /// Saves the versions of the newest [maxWaterVersionDays] days.
  Future<void> setWaterVersions(Map<String, int> versions) {
    final days = versions.keys.toList()..sort();
    final kept = days.length > maxWaterVersionDays
        ? days.sublist(days.length - maxWaterVersionDays)
        : days;
    return _store.write(waterVersionsKey, jsonEncode({for (final day in kept) day: versions[day]}));
  }

  /// Active kcal read from Health Connect for [ownerId], by date key.
  Future<Map<String, double>> burnedByDay(String ownerId) async {
    final saved = PerAccount.read(await _store.read(burnedKey), ownerId);
    if (saved is! Map) return const {};
    return {
      for (final entry in saved.entries)
        if (entry.key case final String day when _dateKey.hasMatch(day))
          if (entry.value case final num kcal) day: kcal.toDouble(),
    };
  }

  Future<void> setBurnedByDay(String ownerId, Map<String, double> kcalByDay) =>
      _writeForAccount(burnedKey, ownerId, kcalByDay);

  static List<BackupTombstone> _tombstones(Object? saved) => [
        if (saved is List)
          for (final item in saved) ?BackupTombstone.tryParse(item),
      ];

  static List<BackupTombstone> _newest(List<BackupTombstone> tombstones) =>
      tombstones.length > BackupSnapshot.maxTombstones
          ? tombstones.sublist(tombstones.length - BackupSnapshot.maxTombstones)
          : tombstones;

  /// One change at a time, so two accounts' values cannot overwrite each
  /// other between the read and the write.
  Future<void> _writes = Future<void>.value();

  /// Saves [value] for [ownerId] under [key], leaving what the other
  /// accounts saved there as it is.
  Future<void> _writeForAccount(String key, String ownerId, Object value) {
    final written = _writes.then((_) async {
      await _store.write(key, PerAccount.write(await _store.read(key), ownerId, value));
    });
    _writes = written.then<void>((_) {}, onError: (_) {});
    return written;
  }
}

/// A setting kept once per account under one storage key, as
/// `{"accounts": {"<account id>": value}}`.
///
/// An entry saved in the earlier single-account form
/// (`{"owner": id, "value": value}`) is still read, and is carried into the
/// new form the first time anything is written.
class PerAccount {
  PerAccount._();

  /// How many accounts are kept; the ones written longest ago go first.
  static const int maxAccounts = 8;

  /// The value saved for [ownerId], or null when there is none or [raw]
  /// cannot be read.
  static Object? read(String? raw, String ownerId) => _accounts(raw)[ownerId];

  /// [raw] with [value] saved for [ownerId].
  static String write(String? raw, String ownerId, Object value) {
    final accounts = _accounts(raw)
      ..remove(ownerId)
      ..[ownerId] = value;
    final owners = accounts.keys.toList();
    for (final owner in owners.take(owners.length > maxAccounts ? owners.length - maxAccounts : 0)) {
      accounts.remove(owner);
    }
    return jsonEncode({'accounts': accounts});
  }

  /// Every account's value, least recently written first.
  static Map<String, Object?> _accounts(String? raw) {
    if (raw == null) return {};
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return {};
    }
    if (decoded is! Map) return {};
    final accounts = decoded['accounts'];
    if (accounts is Map) {
      return {
        for (final entry in accounts.entries)
          if (entry.key case final String owner) owner: entry.value,
      };
    }
    final owner = decoded['owner'];
    return owner is String ? {owner: decoded['value']} : {};
  }
}
