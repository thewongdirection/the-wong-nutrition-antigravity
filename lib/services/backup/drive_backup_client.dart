import 'dart:typed_data';

/// Why a Google Drive request did not succeed. Nothing from the request or
/// the answer (token, file contents, account) is kept with it.
enum DriveFailure {
  /// 401: the token was refused or has expired.
  unauthorized,

  /// 403: Drive access was not granted, or the Drive API is not enabled.
  forbidden,

  /// 404: the file or folder is gone.
  notFound,

  /// 429, still refused after one retry.
  rateLimited,

  /// 5xx, still failing after one retry.
  server,
  timeout,
  offline,

  /// Any other status, or an answer that could not be read.
  invalidResponse,
}

/// The outcome of one Drive request: a value or a [DriveFailure].
class DriveResult<T> {
  const DriveResult.ok(T this.value) : failure = null;
  const DriveResult.failed(DriveFailure this.failure) : value = null;

  final T? value;
  final DriveFailure? failure;

  bool get ok => failure == null;
}

/// One backup file in the app's Drive folder.
class DriveBackupFile {
  const DriveBackupFile({required this.id, required this.name});

  static const String latestName = 'nutrition-backup.json';
  static final RegExp _datedName =
      RegExp(r'^nutrition-backup-(\d{4}-\d{2}-\d{2})\.json$');

  final String id;
  final String name;

  static String datedNameFor(String dateKey) => 'nutrition-backup-$dateKey.json';

  bool get isLatest => name == latestName;

  /// The date in a dated copy's name, or null for any other file.
  String? get dateKey => _datedName.firstMatch(name)?.group(1);
}

/// The Google Drive operations a backup needs. Every method takes the
/// access token for that one call and never throws: each failure comes back
/// as a typed [DriveResult].
abstract class DriveBackupClient {
  static const String folderName = 'The Wong Nutrition';

  /// The id of the app's folder. When it does not exist it is created, or,
  /// with [create] false, the result is [DriveFailure.notFound].
  Future<DriveResult<String>> findOrCreateFolder(String token, {bool create = true});

  /// The latest backup and its dated copies in [folderId].
  Future<DriveResult<List<DriveBackupFile>>> listBackups(String token, String folderId);

  Future<DriveResult<Uint8List>> download(String token, String fileId);

  /// Creates [name] in [folderId], or replaces the contents of
  /// [existingFileId] when given.
  Future<DriveResult<DriveBackupFile>> upload(
    String token, {
    required String folderId,
    required String name,
    required String content,
    String? existingFileId,
  });

  Future<DriveResult<void>> delete(String token, String fileId);
}
