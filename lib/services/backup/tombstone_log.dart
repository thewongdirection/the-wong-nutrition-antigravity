import '../device_settings.dart';
import 'backup_snapshot.dart';

/// Remembers, on this device, which records each account deleted in the app
/// until a backup has carried them to Google Drive. Without it a restore
/// could bring back a meal deleted while Drive was not connected.
class TombstoneLog {
  TombstoneLog(this._settings, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DeviceSettings _settings;
  final DateTime Function() _clock;

  String? _owner;
  List<BackupTombstone> _entries = const [];

  /// One change at a time, so two quick deletions cannot overwrite each other.
  Future<void> _queue = Future<void>.value();

  Future<T> _inTurn<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<List<BackupTombstone>> _load(String ownerId) async {
    if (_owner != ownerId) {
      _entries = await _settings.pendingTombstones(ownerId);
      _owner = ownerId;
    }
    return _entries;
  }

  /// The deletions [ownerId] made that no backup holds yet, oldest first.
  Future<List<BackupTombstone>> pending(String ownerId) =>
      _inTurn(() async => List.of(await _load(ownerId)));

  Future<void> add(String ownerId, String collection, String id) => _inTurn(() async {
        final entries = await _load(ownerId);
        final tombstone = BackupTombstone(
          collection: collection,
          id: id,
          deletedAtUtc: _clock().toUtc().toIso8601String(),
        );
        _entries = [
          ...entries.where((t) => t.key != tombstone.key),
          tombstone,
        ];
        await _settings.setPendingTombstones(ownerId, _entries);
      });

  /// Drops the deletions a backup now holds.
  Future<void> markBackedUp(String ownerId, List<BackupTombstone> backedUp) =>
      _inTurn(() async {
        final done = {for (final t in backedUp) '${t.key}@${t.deletedAtUtc}'};
        final entries = await _load(ownerId);
        _entries = [
          for (final t in entries)
            if (!done.contains('${t.key}@${t.deletedAtUtc}')) t,
        ];
        await _settings.setPendingTombstones(ownerId, _entries);
      });
}
