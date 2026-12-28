import '../device_settings.dart';
import 'backup_snapshot.dart';

/// Remembers, on this device, which records each account deleted in the
/// app.
///
/// A deletion is *pending* until a backup has carried it to Google Drive.
/// After that it is still kept here (the newest
/// [BackupSnapshot.maxTombstones]), together with every deletion a backup
/// run found in Drive, so that neither a restore from an older copy nor a
/// backup written after a damaged or missing file can bring the record
/// back.
class TombstoneLog {
  TombstoneLog(this._settings, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DeviceSettings _settings;
  final DateTime Function() _clock;

  String? _owner;
  List<BackupTombstone> _pending = const [];
  List<BackupTombstone> _backedUp = const [];

  /// One change at a time, so two quick deletions cannot overwrite each other.
  Future<void> _queue = Future<void>.value();

  Future<T> _inTurn<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _load(String ownerId) async {
    if (_owner == ownerId) return;
    final saved = await _settings.tombstones(ownerId);
    _pending = saved.pending;
    _backedUp = saved.backedUp;
    _owner = ownerId;
  }

  Future<void> _save(String ownerId) =>
      _settings.setTombstones(ownerId, pending: _pending, backedUp: _backedUp);

  /// The deletions [ownerId] made that no backup holds yet, oldest first.
  Future<List<BackupTombstone>> pending(String ownerId) => _inTurn(() async {
        await _load(ownerId);
        return List.of(_pending);
      });

  /// Every deletion of [ownerId]'s this device knows of, oldest first:
  /// the pending ones and those already in a backup.
  Future<List<BackupTombstone>> known(String ownerId) => _inTurn(() async {
        await _load(ownerId);
        return BackupSnapshot.mergeTombstones(_backedUp, _pending);
      });

  Future<void> add(String ownerId, String collection, String id) =>
      addAll(ownerId, [(collection: collection, id: id)]);

  /// Records several deletions at once, with one write to the device.
  Future<void> addAll(
    String ownerId,
    List<({String collection, String id})> records,
  ) =>
      _inTurn(() async {
        await _load(ownerId);
        final deletedAt = _clock().toUtc().toIso8601String();
        final added = {
          for (final record in records)
            BackupTombstone.keyFor(record.collection, record.id): BackupTombstone(
              collection: record.collection,
              id: record.id,
              deletedAtUtc: deletedAt,
            ),
        };
        _pending = [
          ..._pending.where((t) => !added.containsKey(t.key)),
          ...added.values,
        ];
        await _save(ownerId);
      });

  /// A backup now holds [inBackup]: none of them is pending any longer,
  /// and all of them stay known on this device.
  Future<void> markBackedUp(String ownerId, List<BackupTombstone> inBackup) =>
      _inTurn(() async {
        await _load(ownerId);
        final done = {for (final t in inBackup) _stamp(t)};
        final stillPending = [
          for (final t in _pending)
            if (!done.contains(_stamp(t))) t,
        ];
        final backedUp = BackupSnapshot.mergeTombstones(_backedUp, inBackup);
        final before = {for (final t in _backedUp) _stamp(t)};
        final unchanged = stillPending.length == _pending.length &&
            backedUp.length == before.length &&
            backedUp.every((t) => before.contains(_stamp(t)));
        if (unchanged) return;
        _pending = stillPending;
        _backedUp = backedUp;
        await _save(ownerId);
      });

  static String _stamp(BackupTombstone tombstone) =>
      '${tombstone.key}@${tombstone.deletedAtUtc}';
}
