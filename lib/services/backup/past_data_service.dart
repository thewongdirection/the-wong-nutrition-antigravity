import 'package:flutter/foundation.dart';

import '../device_settings.dart';
import 'backup_data_source.dart';
import 'drive_session.dart';
import 'past_data_check.dart';
import 'restore_service.dart';
import 'tombstone_log.dart';

/// What the person chose when asked about past data in the Google account.
enum PastDataChoice { restored, startedFresh }

/// How the check after a sign-in ended.
enum PastDataSignInCheck {
  /// Past data was found: [PastDataService.pending] holds what to show.
  asked,

  /// Neither the account nor its Drive backup holds past data.
  nothingFound,

  /// A choice was already made for this account on this device, so the
  /// sheet is not shown again.
  alreadyChosen,

  /// Nobody is signed in, or the account changed during the check.
  stopped,
}

/// Looks for past data in the signed-in Google account, remembers on this
/// device what each account chose to do about it, and carries out
/// "Restore past data".
class PastDataService {
  PastDataService({
    required this.session,
    required this.source,
    required this.eraser,
    required this.settings,
    required this.tombstones,
    required this.restore,
  });

  final DriveSession session;
  final BackupDataSource source;
  final AccountEraser eraser;
  final DeviceSettings settings;
  final TombstoneLog tombstones;
  final RestoreService restore;

  final ValueNotifier<PastDataSummary?> _pending = ValueNotifier(null);
  bool _disposed = false;

  /// Set after a sign-in when the account holds past data and no choice
  /// has been made for it on this device. The app shows the "Past data
  /// found" sheet for it and then calls [clearPending].
  ValueListenable<PastDataSummary?> get pending => _pending;

  void clearPending() {
    if (!_disposed) _pending.value = null;
  }

  /// Called after sign-in, sign-out or an account switch.
  void accountChanged() => clearPending();

  /// Looks in the account's cloud records and in its Drive backup. Changes
  /// nothing. Null when nobody is signed in or the account changed during
  /// the look.
  Future<PastDataSummary?> look() async {
    final ownerId = source.ownerId;
    if (ownerId == null) return null;
    final generation = session.generation;
    final offer = await restore.findOffer();
    final known = await tombstones.known(ownerId);
    if (_disposed || !session.isCurrent(generation) || source.ownerId != ownerId) return null;
    return PastDataSummary.from(
      ownerId: ownerId,
      account: source.records,
      alerts: eraser.alertIds.length,
      offer: offer,
      deletedKeys: {for (final tombstone in known) tombstone.key},
    );
  }

  /// The check made once a sign-in has settled. It asks only when past
  /// data exists and no choice has been made for the account on this device.
  Future<PastDataSignInCheck> checkAfterSignIn() async {
    final ownerId = source.ownerId;
    if (ownerId == null) return PastDataSignInCheck.stopped;
    final generation = session.generation;
    final choice = await settings.pastDataChoice(ownerId);
    if (_disposed || !session.isCurrent(generation)) return PastDataSignInCheck.stopped;
    if (choice.isNotEmpty) return PastDataSignInCheck.alreadyChosen;
    final summary = await look();
    if (summary == null) return PastDataSignInCheck.stopped;
    if (!summary.hasPastData) return PastDataSignInCheck.nothingFound;
    _pending.value = summary;
    return PastDataSignInCheck.asked;
  }

  /// Remembers [choice] for [ownerId] on this device, while that account
  /// is still the one signed in.
  Future<void> recordChoice(String ownerId, PastDataChoice choice) async {
    if (ownerId != source.ownerId) return;
    await settings.setPastDataChoice(ownerId, choice.name);
  }

  /// "Restore past data": keeps everything the account holds and brings in
  /// from the Drive backup every record [summary] found that the account
  /// lacks or that is newer in the backup. With nothing to bring in it
  /// only confirms; either way the choice is remembered once it is done.
  /// Nothing is written or remembered while the account's records have
  /// not all arrived.
  Future<RestoreOutcome> restorePastData(
    PastDataSummary summary, {
    void Function(int written, int total)? onProgress,
  }) async {
    final offer = summary.drive.offer;
    if (summary.ownerId != source.ownerId) {
      return const RestoreOutcome(RestoreEnd.cancelled, written: 0, total: 0);
    }
    if (!source.hasAllRecords) {
      return const RestoreOutcome(RestoreEnd.notLoaded, written: 0, total: 0);
    }
    final outcome = offer == null || summary.drive.toBringIn == 0
        ? const RestoreOutcome(RestoreEnd.completed, written: 0, total: 0)
        : await restore.restore(offer, onProgress: onProgress);
    if (outcome.end == RestoreEnd.completed) {
      await recordChoice(summary.ownerId, PastDataChoice.restored);
    }
    return outcome;
  }

  void dispose() {
    _disposed = true;
    _pending.dispose();
  }
}
