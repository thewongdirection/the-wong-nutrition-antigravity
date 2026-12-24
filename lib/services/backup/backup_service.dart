import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/nutrition_models.dart';
import '../device_settings.dart';
import 'backup_codec.dart';
import 'backup_data_source.dart';
import 'backup_snapshot.dart';
import 'backup_status.dart';
import 'drive_auth.dart';
import 'drive_backup_client.dart';
import 'drive_session.dart';
import 'tombstone_log.dart';

/// Saves the account's records to its Google Drive.
///
/// When the switch is on, a backup runs [debounce] after the last change and
/// whenever [backUpNow] is called. Each run writes `nutrition-backup.json`
/// and that day's dated copy, then removes dated copies beyond the newest
/// [datedCopiesKept]. It never prompts for sign-in, never throws, and a
/// failure never reaches the code that logged the meal.
class BackupService {
  BackupService({
    required this.session,
    required this.source,
    required this.settings,
    required this.tombstones,
    this.debounce = const Duration(seconds: 20),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const int datedCopiesKept = 7;

  final DriveSession session;
  final BackupDataSource source;
  final DeviceSettings settings;
  final TombstoneLog tombstones;
  final Duration debounce;
  final DateTime Function() _clock;

  final ValueNotifier<BackupStatus> _status =
      ValueNotifier(const BackupStatus(BackupPhase.off));

  bool _enabled = false;
  bool _running = false;
  bool _changedWhileRunning = false;
  bool _disposed = false;
  Timer? _timer;
  DateTime? _lastBackupAt;
  DriveFailure? _lastFailure;

  /// Deletions already in the Drive backup, read once per account.
  List<BackupTombstone>? _carried;

  ValueListenable<BackupStatus> get status => _status;
  bool get enabled => _enabled;

  /// Reads the saved switch. Called once when the app starts.
  Future<void> load() async {
    _enabled = await settings.driveBackupEnabled();
    refreshStatus();
  }

  Future<void> setEnabled(bool enabled) async {
    _enabled = enabled;
    if (!enabled) _timer?.cancel();
    refreshStatus();
    await settings.setDriveBackupEnabled(enabled);
    if (enabled) noteChange();
  }

  /// Called after sign-in, sign-out or an account switch.
  void accountChanged() {
    _timer?.cancel();
    _lastBackupAt = null;
    _lastFailure = null;
    _carried = null;
    _changedWhileRunning = false;
    refreshStatus();
  }

  /// Something was recorded or changed: back up once things go quiet.
  void noteChange() {
    if (_disposed || !_enabled || source.ownerId == null) return;
    if (!session.auth.isSupported) return;
    if (_running) {
      _changedWhileRunning = true;
      return;
    }
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(backUpNow()));
  }

  /// A record was deleted in the app. It is remembered whether or not
  /// backup is on, so a later restore cannot bring it back.
  Future<void> noteDeleted(String collection, String id) async {
    final ownerId = source.ownerId;
    if (ownerId == null) return;
    try {
      await tombstones.add(ownerId, collection, id);
    } catch (_) {
      // Remembering a deletion must never fail the deletion itself.
    }
    noteChange();
  }

  /// Runs the Google flow again to get a Drive token, then backs up if the
  /// switch is on. Only ever called from the Profile button.
  Future<DriveConnectResult> reconnect() async {
    final generation = session.generation;
    final result = await session.auth.reconnect();
    if (!session.isCurrent(generation)) {
      session.auth.clear();
      return DriveConnectResult.failed;
    }
    _lastFailure = null;
    refreshStatus();
    if (result == DriveConnectResult.connected) noteChange();
    return result;
  }

  /// Backs up now. Returns whether a backup was written.
  Future<bool> backUpNow() async {
    _timer?.cancel();
    final ownerId = source.ownerId;
    if (_disposed || _running || !_enabled || ownerId == null) return false;
    if (session.auth.accessToken == null) {
      refreshStatus();
      return false;
    }
    final generation = session.generation;
    _running = true;
    _changedWhileRunning = false;
    refreshStatus();
    DriveFailure? failure;
    try {
      failure = await _run(ownerId, generation);
    } catch (_) {
      failure = DriveFailure.invalidResponse;
    }
    _running = false;
    if (!session.isCurrent(generation)) {
      // Signed out or switched account part-way: nothing more is written
      // and this run's outcome says nothing about the new account.
      refreshStatus();
      return false;
    }
    _lastFailure = failure;
    if (failure == null) _lastBackupAt = _clock();
    if (failure == DriveFailure.notFound) session.forgetFolder();
    refreshStatus();
    if (_changedWhileRunning && failure == null) noteChange();
    return failure == null;
  }

  /// One backup run. Returns null on success. After every wait it stops if
  /// the account is no longer the one it started for.
  Future<DriveFailure?> _run(String ownerId, int generation) async {
    bool stale() => !session.isCurrent(generation);

    final folder = await session.folder();
    if (stale() || !folder.ok) return folder.failure;
    final folderId = folder.value!;

    final listed = await session.run((t) => session.client.listBackups(t, folderId));
    if (stale() || !listed.ok) return listed.failure;
    final files = listed.value!;
    final latest = files.where((f) => f.isLatest).firstOrNull;

    final carried = await _carriedTombstones(latest);
    if (stale() || !carried.ok) return carried.failure;
    final pending = await tombstones.pending(ownerId);
    if (stale()) return null;

    final records = source.records;
    final snapshot = BackupSnapshot(
      createdAtUtc: _clock().toUtc().toIso8601String(),
      profile: records.profile,
      meals: records.meals,
      hydration: records.hydration,
      bodyMetrics: records.bodyMetrics,
      savedFoods: records.savedFoods,
      deleted: BackupSnapshot.mergeTombstones(carried.value!, pending),
    );
    final content = BackupCodec.encode(snapshot);

    final uploaded = await session.run((t) => session.client.upload(
          t,
          folderId: folderId,
          name: DriveBackupFile.latestName,
          content: content,
          existingFileId: latest?.id,
        ));
    if (stale() || !uploaded.ok) return uploaded.failure;
    _carried = snapshot.deleted;
    await tombstones.markBackedUp(ownerId, pending);
    if (stale()) return null;

    final datedName = DriveBackupFile.datedNameFor(InputSanitizer.formatDateKey(_clock()));
    final todaysCopy = files.where((f) => f.name == datedName).firstOrNull;
    final dated = await session.run((t) => session.client.upload(
          t,
          folderId: folderId,
          name: datedName,
          content: content,
          existingFileId: todaysCopy?.id,
        ));
    if (stale() || !dated.ok) return dated.failure;

    final datedCopies = [
      for (final file in files)
        if (file.dateKey != null && file.name != datedName) file,
    ]..sort((a, b) => b.dateKey!.compareTo(a.dateKey!));
    // Today's copy is one of the kept copies.
    for (final old in datedCopies.skip(datedCopiesKept - 1)) {
      final removed = await session.run((t) => session.client.delete(t, old.id));
      if (stale()) return null;
      if (!removed.ok && removed.failure != DriveFailure.notFound) return removed.failure;
    }
    return null;
  }

  /// The deletions the Drive backup already lists. They are read from the
  /// previous backup once and carried into every new one. A previous backup
  /// that cannot be read carries nothing; one that cannot be downloaded
  /// stops the run, so its list is never lost.
  Future<DriveResult<List<BackupTombstone>>> _carriedTombstones(
    DriveBackupFile? latest,
  ) async {
    final known = _carried;
    if (known != null) return DriveResult.ok(known);
    if (latest == null) return const DriveResult.ok([]);
    final downloaded = await session.run((t) => session.client.download(t, latest.id));
    if (downloaded.failure == DriveFailure.notFound) return const DriveResult.ok([]);
    if (!downloaded.ok) return DriveResult.failed(downloaded.failure!);
    final decoded = BackupCodec.decodeBytes(downloaded.value!);
    return DriveResult.ok(decoded.snapshot?.deleted ?? const []);
  }

  /// Recomputes the status line, for example after the token has expired.
  void refreshStatus() {
    if (_disposed) return;
    _status.value = _currentStatus();
  }

  BackupStatus _currentStatus() {
    if (!session.auth.isSupported) return const BackupStatus(BackupPhase.unavailable);
    if (source.ownerId == null) return const BackupStatus(BackupPhase.signedOut);
    if (!_enabled) return const BackupStatus(BackupPhase.off);
    if (_running) return const BackupStatus(BackupPhase.backingUp);
    if (session.auth.accessToken == null) {
      return const BackupStatus(BackupPhase.needsReconnect);
    }
    final failure = _lastFailure;
    if (failure != null) return BackupStatus(BackupPhase.failed, failure: failure);
    return BackupStatus(BackupPhase.idle, lastBackupAt: _lastBackupAt);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _status.dispose();
  }
}
