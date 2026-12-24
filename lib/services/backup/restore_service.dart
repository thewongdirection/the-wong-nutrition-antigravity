import 'package:flutter/foundation.dart';

import '../device_settings.dart';
import 'backup_codec.dart';
import 'backup_data_source.dart';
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
}

enum RestoreEnd {
  completed,

  /// A write failed; the records before it were written.
  failed,

  /// The account signed out or changed part-way.
  cancelled,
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
  Future<void> checkAfterSignIn() async {
    final ownerId = source.ownerId;
    final generation = session.generation;
    if (ownerId == null || session.auth.accessToken == null) return;
    final offer = await findOffer();
    if (offer.kind != RestoreOfferKind.available) return;
    final dismissed = await settings.dismissedRestoreChecksum(ownerId);
    if (_disposed || !session.isCurrent(generation)) return;
    if (dismissed != offer.plan!.backupChecksum) _pendingOffer.value = offer;
  }

  /// Remembers "Not now" for this backup, so the sign-in check does not
  /// ask again until the backup changes.
  Future<void> dismiss(RestoreOffer offer) async {
    final ownerId = source.ownerId;
    final checksum = offer.plan?.backupChecksum;
    if (ownerId == null || checksum == null) return;
    await settings.setDismissedRestoreChecksum(ownerId, checksum);
  }

  /// Reads the newest readable backup and plans a restore from it. Creates
  /// nothing in Drive and changes nothing in the account.
  Future<RestoreOffer> findOffer() async {
    final ownerId = source.ownerId;
    if (!session.auth.isSupported || ownerId == null) {
      return const RestoreOffer(RestoreOfferKind.unavailable);
    }
    if (session.auth.accessToken == null) {
      return const RestoreOffer(RestoreOfferKind.needsReconnect);
    }
    final generation = session.generation;
    try {
      final offer = await _findOffer(ownerId);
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

  Future<RestoreOffer> _findOffer(String ownerId) async {
    RestoreOffer failed(DriveFailure? failure) => failure == DriveFailure.unauthorized
        ? const RestoreOffer(RestoreOfferKind.needsReconnect)
        : RestoreOffer(RestoreOfferKind.failed, failure: failure);

    final folder = await session.folder(create: false);
    if (folder.failure == DriveFailure.notFound) {
      return const RestoreOffer(RestoreOfferKind.noBackup);
    }
    if (!folder.ok) return failed(folder.failure);
    final listed = await session.run((t) => session.client.listBackups(t, folder.value!));
    if (!listed.ok) return failed(listed.failure);

    // The latest backup first, then the dated copies from newest to oldest.
    final candidates = [
      ...listed.value!.where((f) => f.isLatest),
      ...listed.value!.where((f) => f.dateKey != null).toList()
        ..sort((a, b) => b.dateKey!.compareTo(a.dateKey!)),
    ];
    if (candidates.isEmpty) return const RestoreOffer(RestoreOfferKind.noBackup);

    var sawUnreadable = false;
    for (final file in candidates) {
      final downloaded = await session.run((t) => session.client.download(t, file.id));
      if (downloaded.failure == DriveFailure.notFound) continue;
      if (!downloaded.ok) return failed(downloaded.failure);
      final decoded = BackupCodec.decodeBytes(downloaded.value!);
      final backup = decoded.snapshot;
      if (backup == null) {
        sawUnreadable = true;
        continue;
      }
      final plan = await _plan(backup, ownerId);
      return RestoreOffer(
        plan.isEmpty ? RestoreOfferKind.upToDate : RestoreOfferKind.available,
        ownerId: ownerId,
        backup: backup,
        plan: plan,
        latestWasUnreadable: sawUnreadable,
        copyDateKey: file.dateKey,
      );
    }
    return RestoreOffer(
      sawUnreadable ? RestoreOfferKind.unreadable : RestoreOfferKind.noBackup,
    );
  }

  Future<RestorePlan> _plan(BackupSnapshot backup, String ownerId) async {
    final deletedHere = await tombstones.pending(ownerId);
    return RestorePlanner.plan(
      backup: backup,
      account: source.records,
      ownerId: ownerId,
      deletedOnDevice: {for (final t in deletedHere) t.key},
    );
  }

  /// Writes the records [offer] found that the account still lacks.
  ///
  /// The plan is worked out again from the account as it is now, and every
  /// record keeps its own id, so running a restore again after it was
  /// interrupted continues where it stopped and never duplicates anything.
  /// It stops at once, writing nothing more, if the account signs out, and
  /// an offer found for one account is never written into another.
  Future<RestoreOutcome> restore(
    RestoreOffer offer, {
    void Function(int written, int total)? onProgress,
  }) async {
    final backup = offer.backup;
    final ownerId = source.ownerId;
    if (backup == null || ownerId == null || offer.ownerId != ownerId) {
      return const RestoreOutcome(RestoreEnd.cancelled, written: 0, total: 0);
    }
    final generation = session.generation;
    final plan = await _plan(backup, ownerId);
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
