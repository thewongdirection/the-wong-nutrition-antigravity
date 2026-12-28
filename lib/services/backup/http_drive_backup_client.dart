import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'backup_codec.dart';
import 'drive_backup_client.dart';

/// [DriveBackupClient] over the Google Drive v3 REST API.
///
/// A 429 or 5xx answer is retried once after [retryDelay]. The token goes in
/// the Authorization header only; no error carries the token, the request
/// or the response body.
class HttpDriveBackupClient implements DriveBackupClient {
  HttpDriveBackupClient({
    http.Client? client,
    this.requestTimeout = const Duration(seconds: 30),
    this.retryDelay = const Duration(seconds: 2),
    Future<void> Function(Duration)? wait,
  })  : _client = client ?? http.Client(),
        _wait = wait ?? Future<void>.delayed;

  static const String _host = 'www.googleapis.com';
  static const String _filesPath = '/drive/v3/files';
  static const String _uploadPath = '/upload/drive/v3/files';
  static const String _folderMime = 'application/vnd.google-apps.folder';
  static final RegExp _driveId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

  final http.Client _client;
  final Duration requestTimeout;
  final Duration retryDelay;
  final Future<void> Function(Duration) _wait;

  @override
  Future<DriveResult<String>> findOrCreateFolder(String token, {bool create = true}) async {
    final found = await _send(token, () => http.Request(
          'GET',
          Uri.https(_host, _filesPath, {
            'q': "name = '${DriveBackupClient.folderName}' and "
                "mimeType = '$_folderMime' and trashed = false",
            'spaces': 'drive',
            'fields': 'files(id,name)',
            'pageSize': '10',
          }),
        ));
    if (!found.ok) return DriveResult.failed(found.failure!);
    final files = _files(found.value!);
    if (files == null) return const DriveResult.failed(DriveFailure.invalidResponse);
    if (files.isNotEmpty) return DriveResult.ok(files.first.id);
    if (!create) return const DriveResult.failed(DriveFailure.notFound);

    final created = await _send(token, () => http.Request(
          'POST',
          Uri.https(_host, _filesPath, {'fields': 'id,name'}),
        )
          ..headers['content-type'] = 'application/json; charset=utf-8'
          ..body = jsonEncode({
            'name': DriveBackupClient.folderName,
            'mimeType': _folderMime,
          }));
    if (!created.ok) return DriveResult.failed(created.failure!);
    final folder = _file(_json(created.value!));
    return folder == null
        ? const DriveResult.failed(DriveFailure.invalidResponse)
        : DriveResult.ok(folder.id);
  }

  @override
  Future<DriveResult<List<DriveBackupFile>>> listBackups(String token, String folderId) async {
    if (!_driveId.hasMatch(folderId)) {
      return const DriveResult.failed(DriveFailure.invalidResponse);
    }
    final listed = await _send(token, () => http.Request(
          'GET',
          Uri.https(_host, _filesPath, {
            'q': "'$folderId' in parents and trashed = false",
            'spaces': 'drive',
            'fields': 'files(id,name)',
            'orderBy': 'name desc',
            'pageSize': '200',
          }),
        ));
    if (!listed.ok) return DriveResult.failed(listed.failure!);
    final files = _files(listed.value!);
    if (files == null) return const DriveResult.failed(DriveFailure.invalidResponse);
    return DriveResult.ok([
      for (final file in files)
        if (file.isLatest || file.dateKey != null || file.isBeforeReset) file,
    ]);
  }

  @override
  Future<DriveResult<Uint8List>> download(String token, String fileId) async {
    if (!_driveId.hasMatch(fileId)) {
      return const DriveResult.failed(DriveFailure.invalidResponse);
    }
    // A file of any size is handed over: the codec refuses one that is too
    // large without reading it, as it refuses any other unreadable backup,
    // so an earlier copy can be used instead.
    final response = await _send(
      token,
      () => http.Request('GET', Uri.https(_host, '$_filesPath/$fileId', {'alt': 'media'})),
      anySize: true,
    );
    if (!response.ok) return DriveResult.failed(response.failure!);
    return DriveResult.ok(response.value!.bodyBytes);
  }

  @override
  Future<DriveResult<DriveBackupFile>> upload(
    String token, {
    required String folderId,
    required String name,
    required String content,
    String? existingFileId,
  }) async {
    final replacing = existingFileId != null;
    if (!_driveId.hasMatch(folderId) || (replacing && !_driveId.hasMatch(existingFileId))) {
      return const DriveResult.failed(DriveFailure.invalidResponse);
    }
    const boundary = 'wong-nutrition-backup-boundary';
    final metadata = jsonEncode({
      'name': name,
      'mimeType': 'application/json',
      // A file's folder is set when it is created and left alone after.
      if (!replacing) 'parents': [folderId],
    });
    final body = '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadata\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$content\r\n'
        '--$boundary--\r\n';
    final query = {'uploadType': 'multipart', 'fields': 'id,name'};
    final response = await _send(token, () => http.Request(
          replacing ? 'PATCH' : 'POST',
          Uri.https(_host, replacing ? '$_uploadPath/$existingFileId' : _uploadPath, query),
        )
          ..headers['content-type'] = 'multipart/related; boundary=$boundary'
          ..bodyBytes = utf8.encode(body));
    if (!response.ok) return DriveResult.failed(response.failure!);
    final file = _file(_json(response.value!));
    return file == null
        ? const DriveResult.failed(DriveFailure.invalidResponse)
        : DriveResult.ok(file);
  }

  @override
  Future<DriveResult<void>> delete(String token, String fileId) async {
    if (!_driveId.hasMatch(fileId)) {
      return const DriveResult.failed(DriveFailure.invalidResponse);
    }
    final response = await _send(
      token,
      () => http.Request('DELETE', Uri.https(_host, '$_filesPath/$fileId')),
    );
    return response.ok ? const DriveResult.ok(null) : DriveResult.failed(response.failure!);
  }

  /// Sends the request [build] makes, once more after a 429 or 5xx, and maps
  /// every way it can go wrong to a [DriveFailure].
  Future<DriveResult<http.Response>> _send(
    String token,
    http.Request Function() build, {
    bool anySize = false,
  }) async {
    DriveResult<http.Response> last = const DriveResult.failed(DriveFailure.server);
    for (var attempt = 0; attempt < 2; attempt++) {
      if (attempt > 0) await _wait(retryDelay);
      last = await _sendOnce(token, build(), anySize: anySize);
      final retry = last.failure == DriveFailure.rateLimited ||
          last.failure == DriveFailure.server;
      if (!retry) break;
    }
    return last;
  }

  Future<DriveResult<http.Response>> _sendOnce(
    String token,
    http.Request request, {
    required bool anySize,
  }) async {
    request.headers['authorization'] = 'Bearer $token';
    try {
      final response = await http.Response.fromStream(
        await _client.send(request).timeout(requestTimeout),
      ).timeout(requestTimeout);
      final status = response.statusCode;
      if (status >= 200 && status < 300) {
        return !anySize && response.bodyBytes.length > BackupCodec.maxBytes
            ? const DriveResult.failed(DriveFailure.invalidResponse)
            : DriveResult.ok(response);
      }
      return DriveResult.failed(switch (status) {
        401 => DriveFailure.unauthorized,
        403 => DriveFailure.forbidden,
        404 => DriveFailure.notFound,
        429 => DriveFailure.rateLimited,
        >= 500 => DriveFailure.server,
        _ => DriveFailure.invalidResponse,
      });
    } on TimeoutException {
      return const DriveResult.failed(DriveFailure.timeout);
    } catch (_) {
      // No connection, DNS failure, or a connection dropped part-way.
      return const DriveResult.failed(DriveFailure.offline);
    }
  }

  static Object? _json(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
  }

  static DriveBackupFile? _file(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! String || name is! String || !_driveId.hasMatch(id)) return null;
    return DriveBackupFile(id: id, name: name);
  }

  /// The files in a list answer, or null when the answer is not a file list.
  static List<DriveBackupFile>? _files(http.Response response) {
    final json = _json(response);
    if (json is! Map || json['files'] is! List) return null;
    final files = <DriveBackupFile>[];
    for (final item in json['files'] as List) {
      final file = _file(item);
      if (file == null) return null;
      files.add(file);
    }
    return files;
  }
}
