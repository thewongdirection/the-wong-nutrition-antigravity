// Requirement B at the HTTP level: the real Drive client, the backup and
// the restore services run against a small in-memory stand-in for the Drive
// v3 REST API. Every HTTP failure class is injected at every request of a
// run. No network; sample data only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_service.dart';
import 'package:the_wong_nutrition/services/backup/backup_status.dart';
import 'package:the_wong_nutrition/services/backup/drive_auth.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/drive_session.dart';
import 'package:the_wong_nutrition/services/backup/http_drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/backup/tombstone_log.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';

import 'support.dart';

/// What the stand-in server does with one request instead of answering it.
enum _Fault { hang, dropConnection, notJson, wrongJson, oddId }

class _Seen {
  _Seen(this.method, this.url, this.headers, this.body);
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String body;
}

/// A stand-in for the part of Drive v3 the app uses.
class _DriveServer {
  final Map<String, String> folders = {}; // id -> name
  final Map<String, ({String name, String parent, String content})> files = {};
  final List<_Seen> seen = [];

  /// Request number (from 0) -> status to answer with.
  final Map<int, int> statusAt = {};
  final Map<int, _Fault> faultAt = {};

  /// Statuses answered to every request of a method while set.
  final Map<String, int> statusForMethod = {};

  /// The only token this server accepts.
  String validToken = fakeToken;
  int _ids = 0;

  http.Client get client => MockClient(_handle);

  String? contentOf(String name) =>
      files.values.where((f) => f.name == name).map((f) => f.content).firstOrNull;

  List<String> get names => [for (final f in files.values) f.name]..sort();

  static http.Response _json(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Future<http.Response> _handle(http.Request request) async {
    final index = seen.length;
    seen.add(_Seen(request.method, request.url, Map.of(request.headers), request.body));

    switch (faultAt[index]) {
      case _Fault.hang:
        return Completer<http.Response>().future;
      case _Fault.dropConnection:
        throw const SocketException('connection lost (sample)');
      case _Fault.notJson:
        return http.Response('<html>proxy sign-in page</html>', 200);
      case _Fault.wrongJson:
        return _json({'files': 'none', 'id': 7});
      case _Fault.oddId:
        return _json({
          'id': "x' or name contains '",
          'name': latestFile,
          'files': [
            {'id': '../../about', 'name': latestFile},
          ],
        });
      case null:
        break;
    }
    final forced = statusAt[index] ?? statusForMethod[request.method];
    if (forced != null) return _json({'error': {'code': forced, 'message': 'sample'}}, forced);
    if (request.headers['authorization'] != 'Bearer $validToken') {
      return _json({'error': {'code': 401}}, 401);
    }

    final path = request.url.path;
    final query = request.url.queryParameters;
    if (request.method == 'GET' && path == '/drive/v3/files') {
      final q = query['q'] ?? '';
      if (q.contains('application/vnd.google-apps.folder')) {
        final name = RegExp(r"name = '([^']*)'").firstMatch(q)?.group(1);
        return _json({
          'files': [
            for (final f in folders.entries)
              if (f.value == name) {'id': f.key, 'name': f.value},
          ],
        });
      }
      final parent = RegExp(r"^'([^']*)' in parents").firstMatch(q)?.group(1);
      if (!folders.containsKey(parent)) return _json({'error': {'code': 404}}, 404);
      final listed = [
        for (final f in files.entries)
          if (f.value.parent == parent) {'id': f.key, 'name': f.value.name},
      ]..sort((a, b) => b['name']!.compareTo(a['name']!));
      return _json({'files': listed});
    }
    if (request.method == 'POST' && path == '/drive/v3/files') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final id = 'folder${++_ids}';
      folders[id] = body['name'] as String;
      return _json({'id': id, 'name': body['name']});
    }
    if (request.method == 'GET' && path.startsWith('/drive/v3/files/')) {
      final file = files[path.split('/').last];
      if (file == null || query['alt'] != 'media') return _json({'error': {'code': 404}}, 404);
      return http.Response.bytes(utf8.encode(file.content), 200);
    }
    if (request.method == 'DELETE' && path.startsWith('/drive/v3/files/')) {
      return files.remove(path.split('/').last) == null
          ? _json({'error': {'code': 404}}, 404)
          : http.Response('', 204);
    }
    if (path.startsWith('/upload/drive/v3/files')) {
      final boundary = RegExp('boundary=(.+)\$')
          .firstMatch(request.headers['content-type'] ?? '')
          ?.group(1);
      if (boundary == null) return _json({'error': {'code': 400}}, 400);
      final parts = [
        for (final part in request.body.split('--$boundary'))
          if (part.contains('\r\n\r\n'))
            part.substring(part.indexOf('\r\n\r\n') + 4, part.length - 2),
      ];
      if (parts.length != 2) return _json({'error': {'code': 400}}, 400);
      final meta = jsonDecode(parts[0]) as Map<String, dynamic>;
      if (request.method == 'PATCH') {
        final id = path.split('/').last;
        final existing = files[id];
        if (existing == null) return _json({'error': {'code': 404}}, 404);
        files[id] = (name: meta['name'] as String, parent: existing.parent, content: parts[1]);
        return _json({'id': id, 'name': meta['name']});
      }
      final parent = (meta['parents'] as List?)?.single as String?;
      if (!folders.containsKey(parent)) return _json({'error': {'code': 404}}, 404);
      final id = 'file${++_ids}';
      files[id] = (name: meta['name'] as String, parent: parent!, content: parts[1]);
      return _json({'id': id, 'name': meta['name']});
    }
    return _json({'error': {'code': 400}}, 400);
  }
}

/// A signed-in device talking to [_DriveServer] through the real client.
class _HttpDevice {
  _HttpDevice(
    this.server, {
    FakeSource? source,
    DateTime? now,
    Duration requestTimeout = const Duration(seconds: 5),
  })  : source = source ?? FakeSource(meals: [sampleMeal('1'), sampleMeal('2')]),
        now = now ?? DateTime(2026, 12, 24, 14, 5),
        auth = FakeDriveAuth(token: fakeToken, now: now ?? DateTime(2026, 12, 24, 14, 5)) {
    final client = HttpDriveBackupClient(
      client: server.client,
      requestTimeout: requestTimeout,
      wait: (delay) async => waits.add(delay),
    );
    session = DriveSession(auth: auth, client: client)..switchAccount(this.source.ownerId);
    auth.acceptToken(fakeToken);
    final settings = DeviceSettings(MemorySettingsStore());
    final tombstones = TombstoneLog(settings, clock: () => this.now);
    backup = BackupService(
      session: session,
      source: this.source,
      settings: settings,
      tombstones: tombstones,
      clock: () => this.now,
    );
    restore = RestoreService(
      session: session,
      source: this.source,
      settings: settings,
      tombstones: tombstones,
    );
  }

  final _DriveServer server;
  final FakeSource source;
  final FakeDriveAuth auth;
  DateTime now;
  final List<Duration> waits = [];
  late final DriveSession session;
  late final BackupService backup;
  late final RestoreService restore;

  BackupStatus get status => backup.status.value;
}

/// A server already holding nine days of backups, and a device on day ten.
Future<(_DriveServer, _HttpDevice)> _withHistory({
  Duration requestTimeout = const Duration(seconds: 5),
}) async {
  final server = _DriveServer();
  final source = FakeSource(
    profile: sampleProfile(),
    meals: [sampleMeal('1'), sampleMeal('2')],
    hydration: [sampleWater('2026-12-20', 750)],
    bodyMetrics: [sampleMetric('1')],
    savedFoods: [sampleFood('1')],
  );
  for (var day = 15; day <= 23; day++) {
    final earlier = _HttpDevice(server, source: source, now: DateTime(2026, 12, day, 9));
    await earlier.backup.setEnabled(true);
    expect(await earlier.backup.backUpNow(), isTrue, reason: 'history day $day');
    earlier.backup.dispose();
  }
  server.seen.clear();
  final device = _HttpDevice(server, source: source, requestTimeout: requestTimeout);
  await device.backup.setEnabled(true);
  return (server, device);
}

/// How many requests one undisturbed run makes on [_withHistory].
Future<int> _requestsInARun() async {
  final (server, device) = await _withHistory();
  expect(await device.backup.backUpNow(), isTrue);
  return server.seen.length;
}

void main() {
  group('over HTTP', () {
    test('a first backup creates the folder once and two files in it', () async {
      final server = _DriveServer();
      final device = _HttpDevice(server);
      await device.backup.setEnabled(true);
      expect(await device.backup.backUpNow(), isTrue);
      expect(server.folders.values, [DriveBackupClient.folderName]);
      expect(server.names, unorderedEquals([latestFile, 'nutrition-backup-2026-12-24.json']));
      expect(BackupCodec.decode(server.contentOf(latestFile)!).ok, isTrue);

      // A second run finds the same folder and replaces the same files.
      expect(await device.backup.backUpNow(), isTrue);
      expect(server.folders, hasLength(1));
      expect(server.files, hasLength(2));
    });

    test('ten days of backups leave the latest and seven dated copies', () async {
      final (server, device) = await _withHistory();
      expect(await device.backup.backUpNow(), isTrue);
      expect(server.names.where((n) => n != latestFile), [
        for (var day = 18; day <= 24; day++) 'nutrition-backup-2026-12-$day.json',
      ]);
      expect(server.names.where((n) => n == latestFile), hasLength(1));
    });

    test('another device finds that backup and restores from it', () async {
      final (server, device) = await _withHistory();
      await device.backup.backUpNow();
      final fresh = _HttpDevice(server, source: FakeSource());
      final offer = await fresh.restore.findOffer();
      expect(offer.kind, RestoreOfferKind.available);
      final outcome = await fresh.restore.restore(offer);
      expect(outcome.end, RestoreEnd.completed);
      expect(sortedIds(fresh.source.meals), ['owner1_meal_1', 'owner1_meal_2']);
      expect(fresh.source.savedFoods, hasLength(1));
      expect(fresh.source.bodyMetrics, hasLength(1));
      expect(fresh.source.hydration.single.waterMl, 750);
    });

    test('looking for a backup creates nothing in Drive', () async {
      final server = _DriveServer();
      final fresh = _HttpDevice(server, source: FakeSource());
      final offer = await fresh.restore.findOffer();
      expect(offer.kind, RestoreOfferKind.noBackup);
      expect(server.folders, isEmpty);
      expect(server.seen.every((r) => r.method == 'GET'), isTrue);
    });

    test('the token travels only in the Authorization header, to Google, over https',
        () async {
      final (server, device) = await _withHistory();
      await device.backup.backUpNow();
      await device.restore.findOffer();
      expect(server.seen, isNotEmpty);
      for (final request in server.seen) {
        expect(request.url.scheme, 'https');
        expect(request.url.host, 'www.googleapis.com');
        expect(request.headers['authorization'], 'Bearer $fakeToken');
        expect(request.url.toString().contains(fakeToken), isFalse, reason: 'token in a URL');
        expect(request.body.contains(fakeToken), isFalse, reason: 'token in a body');
        for (final header in request.headers.entries) {
          if (header.key.toLowerCase() == 'authorization') continue;
          expect(header.value.contains(fakeToken), isFalse, reason: header.key);
        }
      }
    });

    test('sign-in asks Google for per-file Drive access only', () {
      expect(FirebaseDriveAuth.driveFileScope, 'https://www.googleapis.com/auth/drive.file');
      final scopes = FirebaseDriveAuth.provider().scopes;
      expect(scopes, contains(FirebaseDriveAuth.driveFileScope));
      for (final scope in scopes) {
        if (scope.contains('drive')) expect(scope, FirebaseDriveAuth.driveFileScope);
        expect(scope.contains('fitness'), isFalse);
        expect(scope.contains('gmail'), isFalse);
      }
    });

    test('every listing excludes files in the bin', () async {
      final (server, device) = await _withHistory();
      await device.backup.backUpNow();
      for (final request in server.seen.where((r) => r.url.queryParameters.containsKey('q'))) {
        expect(request.url.queryParameters['q'], contains('trashed = false'));
      }
    });
  });

  group('each HTTP failure at each request of a backup', () {
    const plainWords = {
      401: 'Reconnect Google Drive to back up.',
      403: 'Backup failed. Google Drive did not allow it. Reconnect and allow access to Drive.',
      404: 'Backup failed. The backup could not be found. Try again.',
      429: 'Backup failed. Google Drive is busy. Try again in a few minutes.',
      500: 'Backup failed. Google Drive had a problem. Try again later.',
      503: 'Backup failed. Google Drive had a problem. Try again later.',
      400: 'Backup failed. Google Drive gave an answer the app could not read.',
      302: 'Backup failed. Google Drive gave an answer the app could not read.',
    };

    for (final status in plainWords.keys) {
      test('HTTP $status', () async {
        final requests = await _requestsInARun();
        expect(requests, greaterThanOrEqualTo(6));
        for (var at = 0; at < requests; at++) {
          final (server, device) = await _withHistory();
          final retried = status == 429 || status >= 500;
          server.statusAt[at] = status;
          if (retried) server.statusAt[at + 1] = status;
          final reason = 'HTTP $status at request ${at + 1}';

          final bool done;
          try {
            done = await device.backup.backUpNow();
          } catch (error) {
            fail('$reason: threw $error');
          }
          final failed = server.seen[at];
          final tolerated = status == 404 &&
              (failed.method == 'DELETE' || failed.url.queryParameters['alt'] == 'media');
          expect(done, tolerated, reason: reason);
          if (!tolerated) {
            expect(device.status.describe((_) => ''), plainWords[status], reason: reason);
            // Nothing is asked of Drive after the failure.
            expect(server.seen, hasLength(at + (retried ? 2 : 1)), reason: reason);
          }
          expect(device.auth.reconnects, 0, reason: reason);
          if (retried) {
            expect(device.waits, hasLength(1), reason: '$reason: retried once, after a wait');
            expect(server.seen[at + 1].method, failed.method, reason: reason);
            expect(server.seen[at + 1].url, failed.url, reason: reason);
          } else {
            expect(device.waits, isEmpty, reason: reason);
          }

          // Drive never holds a damaged file, whatever was interrupted.
          for (final file in server.files.values) {
            expect(BackupCodec.decode(file.content).ok, isTrue, reason: '$reason ${file.name}');
          }

          // Recovery.
          server.statusAt.clear();
          if (device.auth.accessToken == null) await device.backup.reconnect();
          server.validToken = device.auth.accessToken!;
          expect(await device.backup.backUpNow(), isTrue, reason: '$reason: recovery');
          expect(server.names.where((n) => n == latestFile), hasLength(1), reason: reason);
          expect(server.names.where((n) => n != latestFile), hasLength(7), reason: reason);
          expect(server.folders, hasLength(1), reason: reason);
        }
      });
    }

    for (final status in [429, 500, 502, 503, 504]) {
      test('one HTTP $status answer anywhere is retried and the backup completes', () async {
        final requests = await _requestsInARun();
        for (var at = 0; at < requests; at++) {
          final (server, device) = await _withHistory();
          server.statusAt[at] = status;
          expect(await device.backup.backUpNow(), isTrue, reason: 'request ${at + 1}');
          expect(device.status.phase, BackupPhase.idle);
          expect(server.seen, hasLength(requests + 1));
          expect(server.files.values.where((f) => f.name == latestFile), hasLength(1));
        }
      });
    }

    test('no answer in time at any request: "took too long", never a hang or a throw',
        () async {
      final requests = await _requestsInARun();
      for (var at = 0; at < requests; at++) {
        final (server, device) =
            await _withHistory(requestTimeout: const Duration(milliseconds: 40));
        server.faultAt[at] = _Fault.hang;
        final bool done;
        try {
          done = await device.backup.backUpNow().timeout(const Duration(seconds: 5));
        } catch (error) {
          fail('request ${at + 1}: $error');
        }
        expect(done, isFalse, reason: 'request ${at + 1}');
        expect(
          device.status.describe((_) => ''),
          'Backup failed. Google Drive took too long to answer. Try again.',
          reason: 'request ${at + 1}',
        );
        server.faultAt.clear();
        expect(await device.backup.backUpNow(), isTrue, reason: 'recovery ${at + 1}');
      }
    });

    test('no connection at any request: "No connection", never a throw', () async {
      final requests = await _requestsInARun();
      for (var at = 0; at < requests; at++) {
        final (server, device) = await _withHistory();
        server.faultAt[at] = _Fault.dropConnection;
        final bool done;
        try {
          done = await device.backup.backUpNow();
        } catch (error) {
          fail('request ${at + 1}: $error');
        }
        expect(done, isFalse, reason: 'request ${at + 1}');
        expect(
          device.status.describe((_) => ''),
          'Backup failed. No connection. Try again when you are online.',
          reason: 'request ${at + 1}',
        );
        server.faultAt.clear();
        expect(await device.backup.backUpNow(), isTrue, reason: 'recovery ${at + 1}');
        expect(server.names.where((n) => n != latestFile), hasLength(7));
      }
    });

    for (final fault in [_Fault.notJson, _Fault.wrongJson, _Fault.oddId]) {
      test('an answer that is ${fault.name} at any request is refused, not used', () async {
        final requests = await _requestsInARun();
        for (var at = 0; at < requests; at++) {
          final (server, device) = await _withHistory();
          server.faultAt[at] = fault;
          try {
            await device.backup.backUpNow();
          } catch (error) {
            fail('request ${at + 1}: $error');
          }
          // Whatever the answer said, no id from it reached a URL.
          for (final request in server.seen) {
            final url = request.url.toString();
            expect(url.contains('about'), isFalse, reason: url);
            expect(Uri.decodeFull(url).contains("x' or"), isFalse, reason: url);
          }
          for (final file in server.files.values) {
            expect(BackupCodec.decode(file.content).ok, isTrue, reason: file.name);
          }
          server.faultAt.clear();
          expect(await device.backup.backUpNow(), isTrue, reason: 'recovery ${at + 1}');
        }
      });
    }

    test('the folder deleted in Drive between two backups is made again', () async {
      final (server, device) = await _withHistory();
      expect(await device.backup.backUpNow(), isTrue);
      server.folders.clear();
      server.files.clear();
      // The first try may report the missing folder; the next must work.
      await device.backup.backUpNow();
      expect(await device.backup.backUpNow(), isTrue);
      expect(server.folders, hasLength(1));
      expect(server.names, unorderedEquals([latestFile, 'nutrition-backup-2026-12-24.json']));
    });

    test('the latest file deleted in Drive between two backups is made again', () async {
      final (server, device) = await _withHistory();
      expect(await device.backup.backUpNow(), isTrue);
      server.files.removeWhere((id, f) => f.name == latestFile);
      expect(await device.backup.backUpNow(), isTrue);
      expect(server.names.where((n) => n == latestFile), hasLength(1));
    });
  });

  group('each HTTP failure while looking for a backup to restore', () {
    Future<RestoreOffer> lookWith(void Function(_DriveServer server, int at) arm, int at) async {
      final (server, device) = await _withHistory();
      await device.backup.backUpNow();
      server.seen.clear();
      final fresh = _HttpDevice(
        server,
        source: FakeSource(),
        requestTimeout: const Duration(milliseconds: 40),
      );
      arm(server, at);
      final RestoreOffer offer;
      try {
        offer = await fresh.restore.findOffer().timeout(const Duration(seconds: 5));
      } catch (error) {
        fail('request ${at + 1}: $error');
      }
      expect(fresh.source.writes, isEmpty);
      expect(fresh.auth.reconnects, 0);
      return offer;
    }

    for (final status in [401, 403, 429, 500, 503, 400]) {
      test('HTTP $status', () async {
        for (var at = 0; at < 3; at++) {
          final offer = await lookWith((server, at) {
            server.statusAt[at] = status;
            server.statusAt[at + 1] = status;
          }, at);
          final reason = 'HTTP $status at request ${at + 1}';
          if (status == 401) {
            expect(offer.kind, RestoreOfferKind.needsReconnect, reason: reason);
          } else {
            expect(offer.kind, RestoreOfferKind.failed, reason: reason);
            expect(
              offer.failure,
              switch (status) {
                403 => DriveFailure.forbidden,
                429 => DriveFailure.rateLimited,
                400 => DriveFailure.invalidResponse,
                _ => DriveFailure.server,
              },
              reason: reason,
            );
          }
          expect(offer.plan, isNull, reason: reason);
        }
      });
    }

    test('timeouts and lost connections', () async {
      for (var at = 0; at < 3; at++) {
        final slow = await lookWith((server, at) => server.faultAt[at] = _Fault.hang, at);
        expect(slow.kind, RestoreOfferKind.failed);
        expect(slow.failure, DriveFailure.timeout);
        final offline =
            await lookWith((server, at) => server.faultAt[at] = _Fault.dropConnection, at);
        expect(offline.kind, RestoreOfferKind.failed);
        expect(offline.failure, DriveFailure.offline);
      }
    });

    test('a download larger than the limit is refused unread and an earlier copy offered',
        () async {
      final (server, device) = await _withHistory();
      await device.backup.backUpNow();
      final id = server.files.entries.firstWhere((e) => e.value.name == latestFile).key;
      final file = server.files[id]!;
      // Valid JSON padded with spaces to just over the limit.
      final padded = file.content + ' ' * (BackupCodec.maxBytes + 1 - file.content.length);
      server.files[id] = (name: file.name, parent: file.parent, content: padded);
      final fresh = _HttpDevice(server, source: FakeSource());
      final offer = await fresh.restore.findOffer();
      // BUG: lib/services/backup/http_drive_backup_client.dart:183 answers an
      // over-size body with DriveFailure.invalidResponse, and
      // lib/services/backup/restore_service.dart:181 (`if (!downloaded.ok)
      // return failed(...)`) then gives up on the whole look.
      // Expected: the over-size latest file is refused like any other
      // unreadable backup and the newest valid dated copy is offered.
      // Actual: "The backup could not be checked", and the seven good dated
      // copies are never offered while the over-size file is there.
      expect(offer.kind, RestoreOfferKind.available);
      expect(offer.latestWasUnreadable, isTrue);
      expect(offer.copyDateKey, '2026-12-24');
    });
  });
}
