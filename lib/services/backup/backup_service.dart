import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/nutrition_models.dart';
import '../device_settings.dart';
import 'backup_codec.dart';
import 'backup_data_source.dart';
import 'backup_reader.dart';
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
/// [datedCopiesKept] and any second copy of a file. A run that fails for a
/// passing reason is tried again after each of [retryDelays]. It never
/// prompts for sign-in, never throws, and a failure never reaches the code
/// that logged the meal.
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

  /// How long after a failed run the next try is made, try after try. Once
  /// they are used up the backup waits for the next change or for "Back up
  /// now".
  static const List<Duration> retryDelays = [
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];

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
  Completer<void>? _runEnded;
  bool _changedWhileRunning = false;

  /// A backup was asked for before the account's records had all arrived.
  bool _waitingForRecords = false;
  bool _disposed = false;
  Timer? _timer;
  DateTime? _lastBackupAt;
  DriveFailure? _lastFailure;
  bool _tooLarge = false;

  /// How many of [retryDelays] have been used since the last change.
  int _retries = 0;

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
    _retries = 0;
    refreshStatus();
    await settings.setDriveBackupEnabled(enabled);
    if (enabled) noteChange();
  }

  /// Called after sign-in, sign-out or an account switch.
  void accountChanged() {
    _timer?.cancel();
    _lastBackupAt = null;
    _lastFailure = null;
    _tooLarge = false;
    _retries = 0;
    _changedWhileRunning = false;
    _waitingForRecords = false;
    refreshStatus();
  }

  /// Something was recorded or changed: back up once things go quiet.
  void noteChange() {
    if (_disposed || !_enabled || source.ownerId == null) return;
    if (!session.auth.isSupported) return;
    _retries = 0;
    if (_running) {
      _changedWhileRunning = true;
      return;
    }
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(backUpNow()));
  }

  /// The account's records have all arrived: makes the backup that was
  /// waiting for them, if any.
  void recordsLoaded() {
    refreshStatus();
    if (!_waitingForRecords) return;
    _waitingForRecords = false;
    noteChange();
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

  /// Completes once no backup run is under way.
  Future<void> get idle => _runEnded?.future ?? Future<void>.value();

  /// Backs up now. Returns whether a backup was written. With [evenIfOff]
  /// it also runs while the switch is off: "Start fresh" uses that to
  /// replace a backup that still holds the records it removed.
  Future<bool> backUpNow({bool evenIfOff = false}) async {
    _timer?.cancel();
    final ownerId = source.ownerId;
    if (_disposed || _running || !(_enabled || evenIfOff) || ownerId == null) return false;
    if (session.auth.accessToken == null) {
      refreshStatus();
      return false;
    }
    if (!source.hasAllRecords) {
      _waitingForRecords = true;
      refreshStatus();
      return false;
    }
    final generation = session.generation;
    _running = true;
    final ended = _runEnded = Completer<void>();
    _changedWhileRunning = false;
    refreshStatus();
    _RunEnd end;
    try {
      end = await _run(ownerId, generation);
    } catch (_) {
      end = const _RunEnd(DriveFailure.invalidResponse);
    }
    _running = false;
    _runEnded = null;
    ended.complete();
    if (_disposed) return false;
    if (!session.isCurrent(generation)) {
      // Signed out or switched account part-way: nothing more is written
      // and this run's outcome says nothing about the new account.
      refreshStatus();
      return false;
    }
    _lastFailure = end.failure;
    _tooLarge = end.tooLarge;
    if (end.ok) {
      _lastBackupAt = _clock();
      _retries = 0;
    }
    if (end.failure == DriveFailure.notFound) session.forgetFolder();
    refreshStatus();
    if (_changedWhileRunning) {
      // Whether or not this run worked, the change made during it is not
      // in Drive yet.
      noteChange();
    } else if (end.willPass) {
      _retryLater();
    }
    return end.ok;
  }

  /// Tries again after the next of [retryDelays], if any is left.
  void _retryLater() {
    if (!_enabled || _retries >= retryDelays.length) return;
    _timer?.cancel();
    _timer = Timer(retryDelays[_retries++], () => unawaited(backUpNow()));
  }

  /// One backup run. After every wait it stops if the account is no longer
  /// the one it started for.
  Future<_RunEnd> _run(String ownerId, int generation) async {
    bool stale() => !session.isCurrent(generation);

    final folder = await session.folder();
    if (stale() || !folder.ok) return _RunEnd(folder.failure);
    final folderId = folder.value!;
    final datedName = DriveBackupFile.datedNameFor(InputSanitizer.formatDateKey(_clock()));

    final listed = await session.run((t) => session.client.listBackups(t, folderId));
    if (stale() || !listed.ok) return _RunEnd(listed.failure);
    final files = BackupFiles(listed.value!);
    final end = await _write(ownerId, folderId, files, datedName, stale);
    final createdAFile = files.latest.isEmpty || files.datedNamed(datedName).isEmpty;
    if (stale() || !end.ok || !createdAFile) return end;

    // Another phone may have created the same file at the same moment.
    // Look again; if a name is there twice, write once more, over the copy
    // every phone keeps, and remove the others.
    final again = await session.run((t) => session.client.listBackups(t, folderId));
    if (stale() || !again.ok) return _RunEnd(again.failure);
    final filesNow = BackupFiles(again.value!);
    return filesNow.hasDuplicateOf(datedName)
        ? _write(ownerId, folderId, filesNow, datedName, stale)
        : end;
  }

  /// Writes the latest backup and today's dated copy over the copies in
  /// [files] (or as new files), then removes what is no longer wanted.
  Future<_RunEnd> _write(
    String ownerId,
    String folderId,
    BackupFiles files,
    String datedName,
    bool Function() stale,
  ) async {
    // The deletions Drive already lists are read again on every run,
    // because another phone may have added to them, and joined with every
    // deletion this device knows of. A file that cannot be downloaded
    // stops the run; a damaged or missing one falls back to the newest
    // readable dated copy. So the list written is never shorter than what
    // was known.
    final inDrive = await BackupReader(session).newestReadable(files, isStale: stale);
    if (stale() || inDrive.failure != null) return _RunEnd(inDrive.failure);
    final known = await tombstones.known(ownerId);
    if (stale()) return const _RunEnd();

    final records = source.records;
    final snapshot = BackupSnapshot(
      createdAtUtc: _clock().toUtc().toIso8601String(),
      profile: records.profile,
      meals: records.meals,
      hydration: records.hydration,
      bodyMetrics: records.bodyMetrics,
      savedFoods: records.savedFoods,
      deleted: BackupSnapshot.mergeTombstones(inDrive.deleted, known),
    );
    final content = BackupCodec.tryEncode(snapshot);
    if (content == null) return const _RunEnd.tooLarge();

    final uploaded = await session.run((t) => session.client.upload(
          t,
          folderId: folderId,
          name: DriveBackupFile.latestName,
          content: content,
          existingFileId: files.latest.firstOrNull?.id,
        ));
    if (stale() || !uploaded.ok) return _RunEnd(uploaded.failure);
    await tombstones.markBackedUp(ownerId, snapshot.deleted);
    if (stale()) return const _RunEnd();

    final todaysCopies = files.datedNamed(datedName);
    final dated = await session.run((t) => session.client.upload(
          t,
          folderId: folderId,
          name: datedName,
          content: content,
          existingFileId: todaysCopies.firstOrNull?.id,
        ));
    if (stale() || !dated.ok) return _RunEnd(dated.failure);

    // Second copies of a file, and dated copies beyond the newest kept
    // (today's is one of those).
    final earlierDays = <String>{};
    final unwanted = [
      ...files.latest.skip(1),
      ...todaysCopies.skip(1),
      for (final file in files.dated)
        if (file.name != datedName)
          if (!earlierDays.add(file.dateKey!) || earlierDays.length > datedCopiesKept - 1)
            file,
    ];
    for (final file in unwanted) {
      final removed = await session.run((t) => session.client.delete(t, file.id));
      if (stale()) return const _RunEnd();
      if (!removed.ok && removed.failure != DriveFailure.notFound) {
        return _RunEnd(removed.failure);
      }
    }
    return const _RunEnd();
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
    if (!source.hasAllRecords) return const BackupStatus(BackupPhase.waitingForRecords);
    if (_tooLarge) return const BackupStatus(BackupPhase.tooLarge);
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

/// How one backup run ended.
class _RunEnd {
  /// Done, or failed with [failure].
  const _RunEnd([this.failure]) : tooLarge = false;

  /// The records do not fit in one backup file; nothing was written.
  const _RunEnd.tooLarge()
      : failure = null,
        tooLarge = true;

  final DriveFailure? failure;
  final bool tooLarge;

  bool get ok => failure == null && !tooLarge;

  /// Whether the run failed for a reason that may be gone at the next try,
  /// without the person doing anything.
  bool get willPass =>
      failure != null &&
      failure != DriveFailure.unauthorized &&
      failure != DriveFailure.forbidden;
}
