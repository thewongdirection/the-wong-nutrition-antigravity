import 'package:flutter/foundation.dart';

import '../device_settings.dart';
import 'backup_data_source.dart';
import 'backup_reader.dart';
import 'backup_snapshot.dart';
import 'drive_backup_client.dart';
import 'drive_session.dart';
import 'restore_planner.dart';
import 'tombstone_log.dart';

enum RestoreOfferKind {
  /// A backup holds records the account lacks: [RestoreOffer.plan] lists them.
  available,

  /// A backup was read and the account already has everything in it.
  upToDate,
  noBackup,

  /// No backup file could be read. Nothing was changed.
  unreadable,
  needsReconnect,

  /// Google Drive could not be reached: see [RestoreOffer.failure].
  failed,

  /// No Google sign-in on this build, or nobody is signed in.
  unavailable,
}

/// What a look at the account's Drive backup found.
class RestoreOffer {
  const RestoreOffer(
    this.kind, {
    this.ownerId,
    this.backup,
    this.plan,
    this.latestWasUnreadable = false,
    this.copyDateKey,
    this.failure,
    this.deletedElsewhere = const {},
    this.absentMeansDeleted = false,
  });

  final RestoreOfferKind kind;

  /// The account whose Drive [backup] was read from. A restore runs only
  /// while that account is still the one signed in.
  final String? ownerId;

  /// The backup that was read, when one was.
  final BackupSnapshot? backup;
  final RestorePlan? plan;

  /// The newest backup was damaged, so [backup] is an earlier dated copy.
  final bool latestWasUnreadable;

  /// The day (YYYY-MM-DD) of the dated copy [backup] came from, or null
  /// when it is the latest backup.
  final String? copyDateKey;
  final DriveFailure? failure;

  /// Keys of records listed as deleted in another copy of the latest
  /// backup than the one [backup] was read from.
  final Set<String> deletedElsewhere;

  /// Set by the check after sign-in when the account already holds records
  /// from [backup]: what it lacks is then taken to have been deleted from
  /// it, on this phone or another, and is not offered back.
  final bool absentMeansDeleted;
}

enum RestoreEnd {
  completed,

  /// A write failed; the records before it were written.
  failed,

  /// The account signed out or changed part-way.
  cancelled,

  /// The account's records have not all arrived yet. Nothing was written.
  notLoaded,
}

class RestoreOutcome {
  const RestoreOutcome(this.end, {required this.written, required this.total});

  final RestoreEnd end;
  final int written;
  final int total;
}

/// Finds the account's Drive backup, works out what it could restore, and
/// restores it when asked.
class RestoreService {
  RestoreService({
    required this.session,
    required this.source,
    required this.settings,
    required this.tombstones,
  });

  final DriveSession session;
  final BackupDataSource source;
  final DeviceSettings settings;
  final TombstoneLog tombstones;

  final ValueNotifier<RestoreOffer?> _pendingOffer = ValueNotifier(null);
  bool _disposed = false;

  /// Set after a sign-in when a backup has records to offer and the person
  /// has not already said "Not now" to that backup. The app shows the
  /// restore sheet for it and then calls [clearPendingOffer].
  ValueListenable<RestoreOffer?> get pendingOffer => _pendingOffer;

  void clearPendingOffer() {
    if (!_disposed) _pendingOffer.value = null;
  }

  /// Called after sign-in, sign-out or an account switch.
  void accountChanged() => clearPendingOffer();

  /// Looks for a backup once a sign-in has settled. Quiet unless there is
  /// something to restore.
  ///
  /// A deletion made on a phone that has not backed up since is in no
  /// backup and on no other phone. So when the account still holds records
  /// from the backup, a record it lacks is taken to have been deleted and
  /// is not offered here; a new or emptied account is offered everything.
  /// "Restore from Google Drive" in Profile ([findOffer]) always lists
  /// every record the account lacks.
  Future<void> checkAfterSignIn() async {
    final ownerId = source.ownerId;
    final generation = session.generation;
    if (ownerId == null || session.auth.accessToken == null) return;
    final offer = await _look(absentMeansDeletedIfInUse: true);
    if (offer.kind != RestoreOfferKind.available) return;
    final dismissed = await settings.dismissedRestoreChecksum(ownerId);
    if (_disposed || !session.isCurrent(generation)) return;
    if (dismissed != offer.plan!.backupChecksum) _pendingOffer.value = offer;
  }

  /// Remembers "Not now" for this backup, so the sign-in check does not
  /// ask again until the backup changes. The answer is saved for the
  /// account the offer was found for, and only while it is signed in.
  Future<void> dismiss(RestoreOffer offer) async {
    final ownerId = offer.ownerId;
    final checksum = offer.plan?.backupChecksum;
    if (ownerId == null || ownerId != source.ownerId || checksum == null) return;
    await settings.setDismissedRestoreChecksum(ownerId, checksum);
  }

  /// Reads the newest readable backup and plans a restore from it. Creates
  /// nothing in Drive and changes nothing in the account.
  Future<RestoreOffer> findOffer() => _look(absentMeansDeletedIfInUse: false);

  Future<RestoreOffer> _look({required bool absentMeansDeletedIfInUse}) async {
    final ownerId = source.ownerId;
    if (!session.auth.isSupported || ownerId == null) {
      return const RestoreOffer(RestoreOfferKind.unavailable);
    }
    if (session.auth.accessToken == null) {
      return const RestoreOffer(RestoreOfferKind.needsReconnect);
    }
    final generation = session.generation;
    try {
      final offer = await _findOffer(ownerId, generation, absentMeansDeletedIfInUse);
      return session.isCurrent(generation)
          ? offer
          : const RestoreOffer(RestoreOfferKind.unavailable);
    } catch (_) {
      return const RestoreOffer(
        RestoreOfferKind.failed,
        failure: DriveFailure.invalidResponse,
      );
    }
  }

  /// One look at Drive. After every wait it stops, asking Drive for
  /// nothing more, if the account is no longer the one it started for.
  Future<RestoreOffer> _findOffer(
    String ownerId,
    int generation,
    bool absentMeansDeletedIfInUse,
  ) async {
    const stopped = RestoreOffer(RestoreOfferKind.unavailable);
    bool stale() => !session.isCurrent(generation);
    RestoreOffer failed(DriveFailure? failure) => failure == DriveFailure.unauthorized
        ? const RestoreOffer(RestoreOfferKind.needsReconnect)
        : RestoreOffer(RestoreOfferKind.failed, failure: failure);

    final folder = await session.folder(create: false);
    if (stale()) return stopped;
    if (folder.failure == DriveFailure.notFound) {
      return const RestoreOffer(RestoreOfferKind.noBackup);
    }
    if (!folder.ok) return failed(folder.failure);
    final listed = await session.run((t) => session.client.listBackups(t, folder.value!));
    if (stale()) return stopped;
    if (!listed.ok) return failed(listed.failure);
    final files = BackupFiles(listed.value!);
    if (files.isEmpty) return const RestoreOffer(RestoreOfferKind.noBackup);

    final read = await BackupReader(session).newestReadable(files, isStale: stale);
    if (stale()) return stopped;
    if (read.failure != null) return failed(read.failure);
    final backup = read.backup;
    if (backup == null) {
      return RestoreOffer(
        read.sawUnreadable ? RestoreOfferKind.unreadable : RestoreOfferKind.noBackup,
      );
    }
    final deletedElsewhere = {for (final t in read.deleted) t.key};
    final absentMeansDeleted =
        absentMeansDeletedIfInUse && RestorePlanner.continuesFrom(backup, source.records);
    final plan = await _plan(backup, ownerId, deletedElsewhere, absentMeansDeleted);
    return RestoreOffer(
      plan.isEmpty ? RestoreOfferKind.upToDate : RestoreOfferKind.available,
      ownerId: ownerId,
      backup: backup,
      plan: plan,
      latestWasUnreadable: read.sawUnreadable,
      copyDateKey: read.copyDateKey,
      deletedElsewhere: deletedElsewhere,
      absentMeansDeleted: absentMeansDeleted,
    );
  }

  Future<RestorePlan> _plan(
    BackupSnapshot backup,
    String ownerId,
    Set<String> deletedElsewhere,
    bool absentMeansDeleted,
  ) async {
    final knownHere = await tombstones.known(ownerId);
    return RestorePlanner.plan(
      backup: backup,
      account: source.records,
      ownerId: ownerId,
      deletedOnDevice: {...deletedElsewhere, for (final t in knownHere) t.key},
      absentMeansDeleted: absentMeansDeleted,
    );
  }

  /// Writes the records [offer] found that the account still lacks.
  ///
  /// The plan is worked out again from the account as it is now, and every
  /// record keeps its own id, so running a restore again after it was
  /// interrupted continues where it stopped and never duplicates anything.
  /// It stops at once, writing nothing more, if the account signs out, and
  /// an offer found for one account is never written into another. While
  /// the account's records have not all arrived it writes nothing: a
  /// record that only looks missing would be overwritten by an older copy.
  Future<RestoreOutcome> restore(
    RestoreOffer offer, {
    void Function(int written, int total)? onProgress,
  }) async {
    final backup = offer.backup;
    final ownerId = source.ownerId;
    if (backup == null || ownerId == null || offer.ownerId != ownerId) {
      return const RestoreOutcome(RestoreEnd.cancelled, written: 0, total: 0);
    }
    if (!source.hasAllRecords) {
      return const RestoreOutcome(RestoreEnd.notLoaded, written: 0, total: 0);
    }
    final generation = session.generation;
    final plan = await _plan(
      backup,
      ownerId,
      offer.deletedElsewhere,
      offer.absentMeansDeleted,
    );
    final writes = <Future<void> Function()>[
      if (plan.profile case final profile?) () => source.restoreProfile(profile),
      for (final food in plan.savedFoods) () => source.restoreSavedFood(food),
      for (final metric in plan.bodyMetrics) () => source.restoreBodyMetric(metric),
      for (final day in plan.hydration) () => source.restoreHydration(day),
      for (final meal in plan.meals) () => source.restoreMeal(meal),
    ];
    var written = 0;
    RestoreOutcome end(RestoreEnd how) =>
        RestoreOutcome(how, written: written, total: writes.length);

    for (final write in writes) {
      if (!session.isCurrent(generation) || source.ownerId != ownerId) {
        return end(RestoreEnd.cancelled);
      }
      try {
        await write();
      } catch (_) {
        return end(
          session.isCurrent(generation) ? RestoreEnd.failed : RestoreEnd.cancelled,
        );
      }
      written++;
      onProgress?.call(written, writes.length);
    }
    return end(RestoreEnd.completed);
  }

  void dispose() {
    _disposed = true;
    _pendingOffer.dispose();
  }
}
