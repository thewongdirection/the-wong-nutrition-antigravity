import 'drive_auth.dart';
import 'drive_backup_client.dart';

/// The Drive connection of whoever is signed in, shared by backup and
/// restore.
///
/// Every sign-in, sign-out or account switch starts a new [generation].
/// Long-running work notes the generation it started under and checks
/// [isCurrent] after every wait, so nothing is written for an account that
/// has since signed out, and the next account starts with no token.
class DriveSession {
  DriveSession({required this.auth, required this.client});

  final DriveAuth auth;
  final DriveBackupClient client;

  int _generation = 0;
  String? _ownerId;
  String? _folderId;

  int get generation => _generation;
  String? get ownerId => _ownerId;

  bool isCurrent(int generation) => generation == _generation;

  /// Called on every auth change. Returns whether the account changed; when
  /// it did, the previous account's token and folder are forgotten.
  bool switchAccount(String? ownerId) {
    if (ownerId == _ownerId) return false;
    _generation++;
    _ownerId = ownerId;
    _folderId = null;
    auth.clear();
    return true;
  }

  /// Runs one Drive request with the current token. With no token the
  /// request is not made; a refused token is forgotten.
  Future<DriveResult<T>> run<T>(
    Future<DriveResult<T>> Function(String token) request,
  ) async {
    final token = auth.accessToken;
    if (token == null) return const DriveResult.failed(DriveFailure.unauthorized);
    final generation = _generation;
    final result = await request(token);
    if (result.failure == DriveFailure.unauthorized && isCurrent(generation)) {
      auth.clear();
    }
    return result;
  }

  /// The app's Drive folder, looked up once per account.
  Future<DriveResult<String>> folder({bool create = true}) async {
    final known = _folderId;
    if (known != null) return DriveResult.ok(known);
    final generation = _generation;
    final found = await run((token) => client.findOrCreateFolder(token, create: create));
    if (found.ok && isCurrent(generation)) _folderId = found.value;
    return found;
  }

  /// Forgets the folder, after Drive reported it missing.
  void forgetFolder() => _folderId = null;
}
