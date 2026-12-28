import '../device_settings.dart';
import '../health/health_write_service.dart';
import 'backup_codec.dart';
import 'backup_data_source.dart';
import 'backup_service.dart';
import 'backup_snapshot.dart';
import 'drive_backup_client.dart';
import 'drive_session.dart';
import 'past_data_service.dart';
import 'restore_planner.dart';
import 'restore_service.dart';
import 'tombstone_log.dart';

/// The parts of "Start fresh", in the order they run.
enum ResetStep { safetyCopy, deleting, backup }

enum ResetEnd {
  completed,

  /// The account's records have not all arrived yet. Nothing was changed.
  notLoaded,

  /// No safety copy could be saved, so nothing was deleted. See
  /// [ResetOutcome.safetyCopyProblem].
  safetyCopyNeeded,

  /// A step failed: see [ResetOutcome.failedStep]. Running it again continues.
  failed,

  /// The account signed out or changed part-way. Nothing more was written.
  cancelled,
}

enum SafetyCopyState {
  /// Saved to Drive as [ResetOutcome.safetyCopyName].
  saved,

  /// Neither the account nor its backup held anything to copy.
  nothingToSave,

  /// The person chose to delete without one, or the run stopped before it.
  none,
}

enum SafetyCopyProblem {
  /// There is no Drive token.
  notConnected,

  /// The records do not fit in one backup file.
  tooLarge,

  /// Drive refused or could not be reached: see [ResetOutcome.driveFailure].
  drive,
}

/// What became of the latest backup in Drive.
enum BackupAfterReset {
  /// It was replaced with one that holds none of the removed records.
  replaced,

  /// Backup is off and Drive holds no backup: there was nothing to replace.
  notNeeded,

  /// The backup in Drive was made from another account. It was left alone.
  otherAccount,

  /// Drive is not connected, so a backup there may still hold old records.
  notReplaced,
}

enum HealthCleanup {
  /// The Health Connect switch is off: nothing there was touched.
  off,
  removed,

  /// Health Connect did not accept every removal; the rest wait to be
  /// tried again.
  incomplete,
}

class ResetProgress {
  const ResetProgress(this.step, {this.done = 0, this.total = 0});

  final ResetStep step;

  /// Records removed so far, and how many there are, while deleting.
  final int done;
  final int total;
}

class ResetOutcome {
  const ResetOutcome(
    this.end, {
    this.failedStep,
    this.deleted = 0,
    this.total = 0,
    this.safetyCopy = SafetyCopyState.none,
    this.safetyCopyName,
    this.safetyCopyProblem,
    this.driveFailure,
    this.backup = BackupAfterReset.notNeeded,
    this.health = HealthCleanup.off,
  });

  final ResetEnd end;
  final ResetStep? failedStep;
  final int deleted;
  final int total;
  final SafetyCopyState safetyCopy;
  final String? safetyCopyName;
  final SafetyCopyProblem? safetyCopyProblem;
  final DriveFailure? driveFailure;
  final BackupAfterReset backup;
  final HealthCleanup health;
}

/// "Start fresh": removes everything a Google account holds in the app.
///
/// In order:
///  1. a safety copy of everything (the account's records and whatever
///     its Drive backup holds besides) is saved to the app's Drive folder
///     as `nutrition-backup-before-reset-<UTC time>.json`; unless the
///     person chose to go on without one, nothing is deleted when it
///     cannot be saved;
///  2. every deletion is recorded on this device, then each record is
///     removed through the store, and its Health Connect record with it
///     while that switch is on; last, the profile goes back to defaults;
///  3. the latest backup in Drive is replaced, so it no longer holds what
///     was removed.
///
/// Only records the account holds now are removed, so running it again
/// after it was interrupted continues where it stopped. After every wait
/// it stops, writing nothing more, if the account is no longer the one it
/// started for. A Drive file made from another account, a backup or a
/// safety copy, is never changed or removed. It never prompts for sign-in
/// and never throws.
class AccountResetService {
  AccountResetService({
    required this.session,
    required this.source,
    required this.eraser,
    required this.settings,
    required this.tombstones,
    required this.backup,
    required this.restore,
    required this.pastData,
    this.healthWrite,
    DateTime Function()? clock,
    Future<void> Function(Duration)? wait,
  })  : _clock = clock ?? DateTime.now,
        _wait = wait ?? Future<void>.delayed;

  static const int safetyCopiesKept = 3;

  /// How long the removed records may take to leave the store's lists
  /// before the backup is replaced.
  static const Duration _settleStep = Duration(milliseconds: 100);
  static const int _settleTries = 50;

  final DriveSession session;
  final BackupDataSource source;
  final AccountEraser eraser;
  final DeviceSettings settings;
  final TombstoneLog tombstones;
  final BackupService backup;
  final RestoreService restore;
  final PastDataService pastData;
  final HealthWriteService? healthWrite;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _wait;

  /// With [forOwner], the account the person confirmed the deletion for,
  /// nothing is done when another account is the one signed in.
  Future<ResetOutcome> startFresh({
    String? forOwner,
    bool withoutSafetyCopy = false,
    void Function(ResetProgress progress)? onProgress,
  }) async {
    final ownerId = source.ownerId;
    if (ownerId == null || (forOwner != null && forOwner != ownerId)) {
      return const ResetOutcome(ResetEnd.cancelled);
    }
    if (!source.hasAllRecords) return const ResetOutcome(ResetEnd.notLoaded);
    final generation = session.generation;
    bool stale() => !session.isCurrent(generation) || source.ownerId != ownerId;
    try {
      return await _run(ownerId, stale, withoutSafetyCopy, onProgress);
    } catch (_) {
      return ResetOutcome(stale() ? ResetEnd.cancelled : ResetEnd.failed);
    }
  }

  Future<ResetOutcome> _run(
    String ownerId,
    bool Function() stale,
    bool withoutSafetyCopy,
    void Function(ResetProgress progress)? onProgress,
  ) async {
    const cancelled = ResetOutcome(ResetEnd.cancelled);

    var copy = const _SafetyCopy(SafetyCopyState.none);
    if (!withoutSafetyCopy) {
      onProgress?.call(const ResetProgress(ResetStep.safetyCopy));
      copy = await _saveSafetyCopy(ownerId, stale);
      if (stale()) return cancelled;
      if (copy.problem != null) {
        return ResetOutcome(
          ResetEnd.safetyCopyNeeded,
          failedStep: ResetStep.safetyCopy,
          safetyCopyProblem: copy.problem,
          driveFailure: copy.failure,
        );
      }
    }

    final records = source.records;
    final removals = <_Removal>[
      for (final id in eraser.alertIds) _Removal(() => eraser.eraseAlert(id)),
      for (final meal in records.meals)
        _Removal(
          () => eraser.eraseMeal(meal.id),
          collection: BackupCollection.meals,
          id: meal.id,
          health: (health) => health.mealDeleted(meal.id),
        ),
      for (final day in records.hydration)
        _Removal(
          () => eraser.eraseHydration(day.dateKey),
          collection: BackupCollection.hydration,
          id: '${ownerId}_${day.dateKey}',
          health: (health) => health.hydrationChanged(day.dateKey, 0),
        ),
      for (final metric in records.bodyMetrics)
        _Removal(
          () => eraser.eraseBodyMetric(metric.id),
          collection: BackupCollection.bodyMetrics,
          id: metric.id,
        ),
      for (final food in records.savedFoods)
        _Removal(
          () => eraser.eraseSavedFood(food.id),
          collection: BackupCollection.savedFoods,
          id: food.id,
        ),
      if (records.profile != null) _Removal(eraser.resetProfile),
    ];
    final total = removals.length;
    var deleted = 0;
    final health = healthWrite;
    final healthOn = health != null && health.enabled;
    ResetOutcome end(ResetEnd how, {ResetStep? failedStep, BackupAfterReset? backupAfter}) =>
        ResetOutcome(
          how,
          failedStep: failedStep,
          deleted: deleted,
          total: total,
          safetyCopy: copy.state,
          safetyCopyName: copy.name,
          backup: backupAfter ?? BackupAfterReset.notNeeded,
          health: !healthOn
              ? HealthCleanup.off
              : health.state.value == HealthWriteState.onWithProblem
                  ? HealthCleanup.incomplete
                  : HealthCleanup.removed,
        );

    // Recorded before anything is removed, so that a record removed just
    // before an interruption can never be offered back.
    await tombstones.addAll(ownerId, [
      for (final removal in removals)
        if (removal.collection case final collection?) (collection: collection, id: removal.id!),
    ]);
    for (final removal in removals) {
      if (stale()) return end(ResetEnd.cancelled);
      onProgress?.call(ResetProgress(ResetStep.deleting, done: deleted, total: total));
      try {
        await removal.erase();
      } catch (_) {
        return end(
          stale() ? ResetEnd.cancelled : ResetEnd.failed,
          failedStep: ResetStep.deleting,
        );
      }
      deleted++;
      if (healthOn && removal.health != null && !stale()) await removal.health!(health);
    }
    if (stale()) return end(ResetEnd.cancelled);

    onProgress?.call(ResetProgress(ResetStep.backup, done: deleted, total: total));
    final backupAfter = await _replaceBackup(ownerId, stale);
    if (stale()) return end(ResetEnd.cancelled);
    if (backupAfter == null) return end(ResetEnd.failed, failedStep: ResetStep.backup);

    await settings.setResetSafetyCopy(ownerId, '');
    await pastData.recordChoice(ownerId, PastDataChoice.startedFresh);
    return end(ResetEnd.completed, backupAfter: backupAfter);
  }

  /// Saves the safety copy and removes this account's copies beyond the
  /// newest [safetyCopiesKept]. The copy of a run that has not finished is
  /// kept whatever its age. An account with no records and no goals of
  /// its own has nothing to copy, so running again on an emptied account
  /// never pushes out the copy that holds its records.
  Future<_SafetyCopy> _saveSafetyCopy(String ownerId, bool Function() stale) async {
    const stopped = _SafetyCopy(SafetyCopyState.none);
    if (session.auth.accessToken == null) {
      return const _SafetyCopy.failed(SafetyCopyProblem.notConnected);
    }
    final offer = await restore.findOffer();
    if (stale()) return stopped;
    switch (offer.kind) {
      case RestoreOfferKind.needsReconnect:
      case RestoreOfferKind.unavailable:
        return const _SafetyCopy.failed(SafetyCopyProblem.notConnected);
      case RestoreOfferKind.failed:
        return _SafetyCopy.failed(SafetyCopyProblem.drive, offer.failure);
      case RestoreOfferKind.available:
      case RestoreOfferKind.upToDate:
      case RestoreOfferKind.noBackup:
      case RestoreOfferKind.unreadable:
        break;
    }
    final everything = _withBackup(source.records, offer.plan);
    if ((everything.profile?.isDefault ?? true) &&
        everything.meals.isEmpty &&
        everything.hydration.isEmpty &&
        everything.bodyMetrics.isEmpty &&
        everything.savedFoods.isEmpty) {
      return const _SafetyCopy(SafetyCopyState.nothingToSave);
    }
    final content = BackupCodec.tryEncode(BackupSnapshot(
      createdAtUtc: _clock().toUtc().toIso8601String(),
      profile: everything.profile,
      meals: everything.meals,
      hydration: everything.hydration,
      bodyMetrics: everything.bodyMetrics,
      savedFoods: everything.savedFoods,
      deleted: await tombstones.known(ownerId),
    ));
    if (stale()) return stopped;
    if (content == null) return const _SafetyCopy.failed(SafetyCopyProblem.tooLarge);

    final folder = await session.folder();
    if (stale()) return stopped;
    if (!folder.ok) return _driveProblem(folder.failure);
    final name = DriveBackupFile.beforeResetNameFor(_clock());
    final uploaded = await session.run(
      (t) => session.client.upload(t, folderId: folder.value!, name: name, content: content),
    );
    if (stale()) return stopped;
    if (!uploaded.ok) return _driveProblem(uploaded.failure);

    final unfinished = await settings.resetSafetyCopy(ownerId);
    if (unfinished.isEmpty) await settings.setResetSafetyCopy(ownerId, name);
    if (stale()) return stopped;
    final listed = await session.run((t) => session.client.listBackups(t, folder.value!));
    if (stale()) return stopped;
    // Removing old copies is tidying: a failure there does not stop the reset.
    final copies = [
      for (final file in listed.value ?? const <DriveBackupFile>[])
        if (file.isBeforeReset && file.name != unfinished) file,
    ]..sort((a, b) => b.name.compareTo(a.name));
    var own = 0;
    for (final file in copies) {
      final isOwn = file.id == uploaded.value!.id || await _isOwnCopy(file, ownerId);
      if (stale()) return stopped;
      if (!isOwn || ++own <= safetyCopiesKept) continue;
      await session.run((t) => session.client.delete(t, file.id));
      if (stale()) return stopped;
    }
    return _SafetyCopy(SafetyCopyState.saved, name: name);
  }

  /// Whether the safety copy [file] can be read and was made from the
  /// account [ownerId]. One that cannot be told is never removed.
  Future<bool> _isOwnCopy(DriveBackupFile file, String ownerId) async {
    final downloaded = await session.run((t) => session.client.download(t, file.id));
    if (!downloaded.ok) return false;
    final copy = BackupCodec.decodeBytes(downloaded.value!).snapshot;
    return copy != null && RestorePlanner.isMadeFrom(copy, ownerId);
  }

  static _SafetyCopy _driveProblem(DriveFailure? failure) => failure == DriveFailure.unauthorized
      ? const _SafetyCopy.failed(SafetyCopyProblem.notConnected)
      : _SafetyCopy.failed(SafetyCopyProblem.drive, failure);

  /// [account] together with the records in [plan]: what the account would
  /// hold after a full restore from its backup.
  static AccountRecords _withBackup(AccountRecords account, RestorePlan? plan) {
    if (plan == null || plan.isEmpty) return account;
    final days = {for (final day in plan.hydration) day.dateKey};
    final metrics = {for (final metric in plan.bodyMetrics) metric.id};
    return AccountRecords(
      profile: plan.profile ?? account.profile,
      meals: [...account.meals, ...plan.meals],
      hydration: [
        ...account.hydration.where((day) => !days.contains(day.dateKey)),
        ...plan.hydration,
      ],
      bodyMetrics: [
        ...account.bodyMetrics.where((metric) => !metrics.contains(metric.id)),
        ...plan.bodyMetrics,
      ],
      savedFoods: [...account.savedFoods, ...plan.savedFoods],
    );
  }

  /// Replaces the latest backup once the removed records have left the
  /// store. Null when it should have been replaced and could not be.
  Future<BackupAfterReset?> _replaceBackup(String ownerId, bool Function() stale) async {
    if (!session.auth.isSupported) return BackupAfterReset.notNeeded;
    if (session.auth.accessToken == null) return BackupAfterReset.notReplaced;
    final inDrive = await restore.findOffer();
    if (stale()) return null;
    switch (inDrive.kind) {
      case RestoreOfferKind.needsReconnect:
      case RestoreOfferKind.unavailable:
      case RestoreOfferKind.failed:
        return null;
      case RestoreOfferKind.noBackup:
        if (!backup.enabled) return BackupAfterReset.notNeeded;
      case RestoreOfferKind.unreadable:
        break;
      case RestoreOfferKind.available:
      case RestoreOfferKind.upToDate:
        if (!RestorePlanner.belongsTo(inDrive.backup!, ownerId)) {
          return BackupAfterReset.otherAccount;
        }
    }
    for (var tries = 0; !_isEmpty(source.records); tries++) {
      if (tries == _settleTries) return null;
      await _wait(_settleStep);
      if (stale()) return null;
    }
    // A run already under way may have read the records before they were
    // removed, so it is waited for and the backup is written again.
    for (var tries = 0; tries < 3; tries++) {
      await backup.idle;
      if (stale()) return null;
      if (await backup.backUpNow(evenIfOff: true)) return BackupAfterReset.replaced;
      if (stale()) return null;
    }
    return null;
  }

  static bool _isEmpty(AccountRecords records) =>
      records.meals.isEmpty &&
      records.hydration.isEmpty &&
      records.bodyMetrics.isEmpty &&
      records.savedFoods.isEmpty;
}

/// One record to remove: how, under which deletion it is recorded (none
/// for an alert or the profile), and its Health Connect record, if any.
class _Removal {
  const _Removal(this.erase, {this.collection, this.id, this.health});

  final Future<void> Function() erase;
  final String? collection;
  final String? id;
  final Future<void> Function(HealthWriteService health)? health;
}

/// How saving the safety copy ended.
class _SafetyCopy {
  const _SafetyCopy(this.state, {this.name})
      : problem = null,
        failure = null;

  const _SafetyCopy.failed(SafetyCopyProblem this.problem, [this.failure])
      : state = SafetyCopyState.none,
        name = null;

  final SafetyCopyState state;
  final String? name;
  final SafetyCopyProblem? problem;
  final DriveFailure? failure;
}
