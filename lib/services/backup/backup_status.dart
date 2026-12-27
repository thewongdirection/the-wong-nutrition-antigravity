import 'drive_backup_client.dart';

enum BackupPhase {
  /// This build has no Google sign-in, so there is nowhere to back up to.
  unavailable,
  signedOut,

  /// The "Back up to Google Drive" switch is off.
  off,

  /// There is no usable Drive token; the person must reconnect.
  needsReconnect,

  /// The account's records have not all arrived from the cloud yet. The
  /// backup waits, so a full one is never replaced with less.
  waitingForRecords,
  backingUp,

  /// On and connected; [BackupStatus.lastBackupAt] says when it last ran.
  idle,
  failed,

  /// The account holds more than one backup file can: nothing was written.
  tooLarge,
}

/// What the backup is doing, for the status line in Profile.
class BackupStatus {
  const BackupStatus(this.phase, {this.lastBackupAt, this.failure});

  final BackupPhase phase;

  /// Local time of the last successful backup in this run of the app.
  final DateTime? lastBackupAt;

  /// Set when [phase] is [BackupPhase.failed].
  final DriveFailure? failure;

  /// A plain sentence for the status line. [formatTime] turns the last
  /// backup time into words.
  String describe(String Function(DateTime) formatTime) => switch (phase) {
        BackupPhase.unavailable => 'Google Drive backup needs cloud sync, which is off here.',
        BackupPhase.signedOut => 'Sign in with Google to back up.',
        BackupPhase.off => 'Backup is off.',
        BackupPhase.needsReconnect => 'Reconnect Google Drive to back up.',
        BackupPhase.waitingForRecords => 'Waiting for your records to load before backing up.',
        BackupPhase.backingUp => 'Backing up…',
        BackupPhase.idle => lastBackupAt == null
            ? 'Not backed up yet.'
            : 'Last backed up ${formatTime(lastBackupAt!)}.',
        BackupPhase.failed => 'Backup failed. ${describeDriveFailure(failure)}',
        BackupPhase.tooLarge =>
          'Not backed up: this account holds more than one backup can.',
      };
}

/// A plain reason for a Drive failure, with no technical detail.
String describeDriveFailure(DriveFailure? failure) => switch (failure) {
      DriveFailure.unauthorized => 'Reconnect Google Drive and try again.',
      DriveFailure.forbidden =>
        'Google Drive did not allow it. Reconnect and allow access to Drive.',
      DriveFailure.notFound => 'The backup could not be found. Try again.',
      DriveFailure.rateLimited => 'Google Drive is busy. Try again in a few minutes.',
      DriveFailure.server => 'Google Drive had a problem. Try again later.',
      DriveFailure.timeout => 'Google Drive took too long to answer. Try again.',
      DriveFailure.offline => 'No connection. Try again when you are online.',
      DriveFailure.invalidResponse || null =>
        'Google Drive gave an answer the app could not read.',
    };
