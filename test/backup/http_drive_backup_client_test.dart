import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/http_drive_backup_client.dart';

const _token = 'test-token';

/// A client that answers each request from [answers] in turn (the last one
/// repeats) and records every request.
({HttpDriveBackupClient drive, List<http.Request> requests, List<Duration> waits}) _drive(
  List<http.Response> answers,
) {
  final requests = <http.Request>[];
  final waits = <Duration>[];
  var next = 0;
  final client = MockClient((request) async {
    requests.add(request);
    final answer = answers[next < answers.length ? next : answers.length - 1];
    next++;
    return answer;
  });
  final drive = HttpDriveBackupClient(
    client: client,
    wait: (delay) async => waits.add(delay),
  );
  return (drive: drive, requests: requests, waits: waits);
}

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  group('folder', () {
    test('an existing folder is found and nothing is created', () async {
      final t = _drive([
        _json({
          'files': [
            {'id': 'folder1', 'name': 'The Wong Nutrition'},
          ],
        }),
      ]);
      final result = await t.drive.findOrCreateFolder(_token);
      expect(result.value, 'folder1');
      expect(t.requests, hasLength(1));
      final request = t.requests.single;
      expect(request.method, 'GET');
      expect(request.url.host, 'www.googleapis.com');
      expect(request.url.path, '/drive/v3/files');
      expect(request.url.queryParameters['q'], contains("name = 'The Wong Nutrition'"));
      expect(request.url.queryParameters['q'], contains('trashed = false'));
      expect(request.headers['authorization'], 'Bearer $_token');
    });

    test('a missing folder is created', () async {
      final t = _drive([
        _json({'files': <Object>[]}),
        _json({'id': 'newFolder', 'name': 'The Wong Nutrition'}),
      ]);
      final result = await t.drive.findOrCreateFolder(_token);
      expect(result.value, 'newFolder');
      expect(t.requests.last.method, 'POST');
      expect(jsonDecode(t.requests.last.body), {
        'name': 'The Wong Nutrition',
        'mimeType': 'application/vnd.google-apps.folder',
      });
    });

    test('with create off, a missing folder is not found and not created', () async {
      final t = _drive([_json({'files': <Object>[]})]);
      final result = await t.drive.findOrCreateFolder(_token, create: false);
      expect(result.failure, DriveFailure.notFound);
      expect(t.requests, hasLength(1));
    });
  });

  test('listing keeps only the backup and its dated copies', () async {
    final t = _drive([
      _json({
        'files': [
          {'id': 'a', 'name': 'nutrition-backup.json'},
          {'id': 'b', 'name': 'nutrition-backup-2026-12-24.json'},
          {'id': 'c', 'name': 'holiday.jpg'},
          {'id': 'd', 'name': 'nutrition-backup-latest.json'},
        ],
      }),
    ]);
    final result = await t.drive.listBackups(_token, 'folder1');
    expect(result.value!.map((f) => f.id), ['a', 'b']);
    expect(result.value!.first.isLatest, isTrue);
    expect(result.value!.last.dateKey, '2026-12-24');
    expect(t.requests.single.url.queryParameters['q'], "'folder1' in parents and trashed = false");
  });

  test('download returns the file bytes', () async {
    final t = _drive([http.Response('{"x":1}', 200)]);
    final result = await t.drive.download(_token, 'file1');
    expect(utf8.decode(result.value!), '{"x":1}');
    expect(t.requests.single.url.path, '/drive/v3/files/file1');
    expect(t.requests.single.url.queryParameters['alt'], 'media');
  });

  group('upload', () {
    test('a new file is created in the folder', () async {
      final t = _drive([_json({'id': 'file9', 'name': 'nutrition-backup.json'})]);
      final result = await t.drive.upload(
        _token,
        folderId: 'folder1',
        name: 'nutrition-backup.json',
        content: '{"hello":"world"}',
      );
      expect(result.value!.id, 'file9');
      final request = t.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/upload/drive/v3/files');
      expect(request.url.queryParameters['uploadType'], 'multipart');
      expect(request.headers['content-type'], startsWith('multipart/related; boundary='));
      expect(request.body, contains('"parents":["folder1"]'));
      expect(request.body, contains('{"hello":"world"}'));
    });

    test('an existing file is replaced in place', () async {
      final t = _drive([_json({'id': 'file9', 'name': 'nutrition-backup.json'})]);
      await t.drive.upload(
        _token,
        folderId: 'folder1',
        name: 'nutrition-backup.json',
        content: '{}',
        existingFileId: 'file9',
      );
      final request = t.requests.single;
      expect(request.method, 'PATCH');
      expect(request.url.path, '/upload/drive/v3/files/file9');
      expect(request.body, isNot(contains('parents')));
    });
  });

  test('delete removes the file', () async {
    final t = _drive([http.Response('', 204)]);
    final result = await t.drive.delete(_token, 'file1');
    expect(result.ok, isTrue);
    expect(t.requests.single.method, 'DELETE');
    expect(t.requests.single.url.path, '/drive/v3/files/file1');
  });

  group('failures come back typed, never thrown', () {
    for (final (status, failure) in [
      (401, DriveFailure.unauthorized),
      (403, DriveFailure.forbidden),
      (404, DriveFailure.notFound),
      (400, DriveFailure.invalidResponse),
    ]) {
      test('$status is ${failure.name}, with no retry', () async {
        final t = _drive([_json({'error': 'x'}, status)]);
        final result = await t.drive.listBackups(_token, 'folder1');
        expect(result.failure, failure);
        expect(t.requests, hasLength(1));
        expect(t.waits, isEmpty);
      });
    }

    test('429 is retried once after the backoff, then succeeds', () async {
      final t = _drive([_json({}, 429), _json({'files': <Object>[]})]);
      final result = await t.drive.listBackups(_token, 'folder1');
      expect(result.ok, isTrue);
      expect(t.requests, hasLength(2));
      expect(t.waits, [const Duration(seconds: 2)]);
    });

    test('429 twice is rate limited, after exactly one retry', () async {
      final t = _drive([_json({}, 429)]);
      final result = await t.drive.listBackups(_token, 'folder1');
      expect(result.failure, DriveFailure.rateLimited);
      expect(t.requests, hasLength(2));
    });

    test('a 5xx is retried once, then reported as a server failure', () async {
      final t = _drive([_json({}, 503), _json({}, 500)]);
      final result = await t.drive.download(_token, 'file1');
      expect(result.failure, DriveFailure.server);
      expect(t.requests, hasLength(2));
    });

    test('a request that never answers is a timeout', () async {
      final drive = HttpDriveBackupClient(
        client: MockClient((_) => Completer<http.Response>().future),
        requestTimeout: const Duration(milliseconds: 20),
      );
      expect((await drive.listBackups(_token, 'folder1')).failure, DriveFailure.timeout);
    });

    test('no connection is offline', () async {
      final drive = HttpDriveBackupClient(
        client: MockClient((_) async => throw http.ClientException('no route')),
      );
      expect((await drive.delete(_token, 'file1')).failure, DriveFailure.offline);
    });

    test('an answer that is not the expected JSON is an invalid response', () async {
      final notJson = _drive([http.Response('<html>', 200)]);
      expect(
        (await notJson.drive.listBackups(_token, 'folder1')).failure,
        DriveFailure.invalidResponse,
      );
      final noId = _drive([_json({'name': 'x'})]);
      expect(
        (await noId.drive.upload(_token, folderId: 'folder1', name: 'x', content: '{}')).failure,
        DriveFailure.invalidResponse,
      );
    });

    test('an id that could change the query or the path is refused unsent', () async {
      final t = _drive([_json({'files': <Object>[]})]);
      expect(
        (await t.drive.listBackups(_token, "x' or name contains '")).failure,
        DriveFailure.invalidResponse,
      );
      expect((await t.drive.download(_token, '../about')).failure, DriveFailure.invalidResponse);
      expect((await t.drive.delete(_token, 'a/b')).failure, DriveFailure.invalidResponse);
      expect(t.requests, isEmpty);
    });
  });
}
