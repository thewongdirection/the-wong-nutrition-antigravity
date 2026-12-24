import 'backup_codec.dart';
import 'backup_snapshot.dart';
import 'drive_backup_client.dart';
import 'drive_session.dart';

/// The backup files in the app's Drive folder, put in a fixed order.
///
/// Two phones that make the first backup of an account (or of a day) at the
/// same moment each create the file, so a name can be there twice. Every
/// phone sorts the copies the same way, by file id, and so agrees on which
/// one to keep.
class BackupFiles {
  BackupFiles(List<DriveBackupFile> listed)
      : latest = [
          for (final file in listed)
            if (file.isLatest) file,
        ]..sort(_byId),
        dated = [
          for (final file in listed)
            if (file.dateKey != null) file,
        ]..sort((a, b) {
            final byDay = b.dateKey!.compareTo(a.dateKey!);
            return byDay != 0 ? byDay : _byId(a, b);
          });

  /// Every file named `nutrition-backup.json`; the first is the one kept.
  final List<DriveBackupFile> latest;

  /// The dated copies, newest day first; of two copies of one day the
  /// first is the one kept.
  final List<DriveBackupFile> dated;

  bool get isEmpty => latest.isEmpty && dated.isEmpty;

  /// The dated copies named [name]; the first is the one kept.
  List<DriveBackupFile> datedNamed(String name) => [
        for (final file in dated)
          if (file.name == name) file,
      ];

  /// Whether `nutrition-backup.json` or the dated copy [datedName] is
  /// there more than once.
  bool hasDuplicateOf(String datedName) =>
      latest.length > 1 || datedNamed(datedName).length > 1;

  static int _byId(DriveBackupFile a, DriveBackupFile b) => a.id.compareTo(b.id);
}

/// What reading the backups in Drive found.
class BackupRead {
  const BackupRead({
    this.failure,
    this.backup,
    this.copyDateKey,
    this.sawUnreadable = false,
    this.deleted = const [],
  });

  /// Set when a file could not be downloaded for a reason other than its
  /// being gone. Nothing is known then, and nothing else is set.
  final DriveFailure? failure;

  /// The newest backup that could be read, or null when none could.
  final BackupSnapshot? backup;

  /// The day (YYYY-MM-DD) of the dated copy [backup] came from, or null
  /// when it is the latest backup.
  final String? copyDateKey;

  /// A file newer than [backup] was damaged, too large or not a backup.
  final bool sawUnreadable;

  /// The deletions listed in [backup] and in every other readable copy of
  /// the latest backup, as one list.
  final List<BackupTombstone> deleted;
}

/// Reads the newest backup in Drive that can be read.
class BackupReader {
  const BackupReader(this.session);

  final DriveSession session;

  /// Tries every copy of the latest backup, then the dated copies from the
  /// newest day back, and stops at the first that passes every check of
  /// [BackupCodec.decodeBytes]. A file that has gone since it was listed
  /// is passed over. It asks Drive for nothing more once [isStale] says
  /// the account has changed; the caller then discards the answer.
  ///
  /// Every backup carries forward the deletions of the one it replaces, so
  /// the newest readable file lists all that any older readable one does.
  Future<BackupRead> newestReadable(
    BackupFiles files, {
    required bool Function() isStale,
  }) async {
    var sawUnreadable = false;

    BackupSnapshot? newest;
    var deleted = const <BackupTombstone>[];
    for (final file in files.latest) {
      final read = await _read(file);
      if (isStale()) return const BackupRead();
      if (read.failure != null) return BackupRead(failure: read.failure);
      final snapshot = read.snapshot;
      if (snapshot == null) {
        sawUnreadable = sawUnreadable || read.unreadable;
        continue;
      }
      deleted = BackupSnapshot.mergeTombstones(deleted, snapshot.deleted);
      if (newest == null || BackupTime.isLater(snapshot.createdAtUtc, newest.createdAtUtc)) {
        newest = snapshot;
      }
    }
    if (newest != null) return BackupRead(backup: newest, deleted: deleted);

    for (final file in files.dated) {
      final read = await _read(file);
      if (isStale()) return const BackupRead();
      if (read.failure != null) return BackupRead(failure: read.failure);
      final snapshot = read.snapshot;
      if (snapshot == null) {
        sawUnreadable = sawUnreadable || read.unreadable;
        continue;
      }
      return BackupRead(
        backup: snapshot,
        copyDateKey: file.dateKey,
        sawUnreadable: sawUnreadable,
        deleted: snapshot.deleted,
      );
    }
    return BackupRead(sawUnreadable: sawUnreadable);
  }

  /// One file: its snapshot, or why there is none.
  Future<({BackupSnapshot? snapshot, bool unreadable, DriveFailure? failure})> _read(
    DriveBackupFile file,
  ) async {
    final downloaded = await session.run((t) => session.client.download(t, file.id));
    if (downloaded.failure == DriveFailure.notFound) {
      return (snapshot: null, unreadable: false, failure: null);
    }
    if (!downloaded.ok) return (snapshot: null, unreadable: false, failure: downloaded.failure);
    final snapshot = BackupCodec.decodeBytes(downloaded.value!).snapshot;
    return (snapshot: snapshot, unreadable: snapshot == null, failure: null);
  }
}
