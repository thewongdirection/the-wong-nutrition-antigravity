import 'dart:convert';

import 'backup/backup_snapshot.dart';
import 'local_settings_store.dart';

/// The app's device-local settings, read and written through a
/// [LocalSettingsStore]. The two switches belong to the device; the restore
/// answer, the list of deletions and the burned calories belong to one
/// account and are ignored for any other.
class DeviceSettings {
  DeviceSettings(this._store);

  static const String healthWriteKey = 'health_write_enabled';
  static const String driveBackupKey = 'drive_backup_enabled';
  static const String dismissedRestoreKey = 'restore_dismissed';
  static const String tombstonesKey = 'pending_tombstones';
  static const String burnedKey = 'burned_by_day';

  /// How many deletions are remembered on the device between backups.
  static const int maxPendingTombstones = 500;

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
    final saved = _readOwned(await _store.read(dismissedRestoreKey), ownerId);
    return saved is String ? saved : '';
  }

  Future<void> setDismissedRestoreChecksum(String ownerId, String checksum) =>
      _store.write(dismissedRestoreKey, _owned(ownerId, checksum));

  /// Deletions made by [ownerId] on this device, oldest first.
  Future<List<BackupTombstone>> pendingTombstones(String ownerId) async {
    final saved = _readOwned(await _store.read(tombstonesKey), ownerId);
    if (saved is! List) return const [];
    return [
      for (final item in saved)
        ?BackupTombstone.tryParse(item),
    ];
  }

  Future<void> setPendingTombstones(
    String ownerId,
    List<BackupTombstone> tombstones,
  ) {
    final kept = tombstones.length > maxPendingTombstones
        ? tombstones.sublist(tombstones.length - maxPendingTombstones)
        : tombstones;
    return _store.write(
      tombstonesKey,
      _owned(ownerId, [for (final t in kept) t.toMap()]),
    );
  }

  /// Active kcal read from Health Connect for [ownerId], by date key.
  Future<Map<String, double>> burnedByDay(String ownerId) async {
    final saved = _readOwned(await _store.read(burnedKey), ownerId);
    if (saved is! Map) return const {};
    return {
      for (final entry in saved.entries)
        if (entry.key case final String day when _dateKey.hasMatch(day))
          if (entry.value case final num kcal) day: kcal.toDouble(),
    };
  }

  Future<void> setBurnedByDay(String ownerId, Map<String, double> kcalByDay) =>
      _store.write(burnedKey, _owned(ownerId, kcalByDay));

  static String _owned(String ownerId, Object value) =>
      jsonEncode({'owner': ownerId, 'value': value});

  /// The value saved for [ownerId], or null when the entry is missing,
  /// unreadable or another account's.
  static Object? _readOwned(String? raw, String ownerId) {
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['owner'] == ownerId) return decoded['value'];
    } on FormatException {
      // Treated as not saved.
    }
    return null;
  }
}
