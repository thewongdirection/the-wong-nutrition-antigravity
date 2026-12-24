// Helpers for the acceptance suite of health writing, Drive backup, restore
// and burned calories. Sample data only: no real person, account, health
// figure, photo or credential appears here. Tokens and keys are plainly
// fake strings.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_service.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/backup_status.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/drive_session.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/backup/tombstone_log.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/food_database_service.dart';
import 'package:the_wong_nutrition/services/health/active_energy_reader.dart';
import 'package:the_wong_nutrition/services/health/health_record_mapper.dart';
import 'package:the_wong_nutrition/services/health/health_writer.dart';
import 'package:the_wong_nutrition/services/health_connect_service.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/meal_photo_analyzer.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import '../backup/support.dart';

export '../backup/support.dart';

/// Plainly fake secrets. They are searched for in everything the app writes.
const String fakeToken = 'test-token-not-real';
const String fakeTokenB = 'test-token-not-real-second-account';
const String fakeGeminiKey = 'test-gemini-key-not-real-0123456789';
const String fakeEmail = 'sample.person@example.invalid';

const String latestFile = 'nutrition-backup.json';

/// A [FakeDrive] that can run a hook after any call and fail chosen calls.
class HookedDrive extends FakeDrive {
  /// Runs after call number [index] (from 0) has been applied to the fake
  /// Drive and before its answer reaches the app: the moment a person could
  /// sign out "while the request was in the air".
  void Function(int index, String call)? afterCall;

  /// Calls (by index, from 0) that fail with the given failure and change
  /// nothing in the fake Drive.
  final Map<int, DriveFailure> failAt = {};

  /// Every call of these verbs fails, until removed.
  final Map<String, DriveFailure> failAlways = {};

  int _index = 0;

  /// Forgets the calls so far, so the next call is number 0 again.
  void restart() {
    _index = 0;
    calls.clear();
    tokens.clear();
  }

  Future<DriveResult<T>> _wrap<T>(
    String verb,
    Future<DriveResult<T>> Function() real,
  ) async {
    final index = _index++;
    final failure = failAt[index] ?? failAlways[verb];
    final DriveResult<T> result;
    if (failure != null) {
      calls.add('$verb (failed)');
      result = DriveResult.failed(failure);
    } else {
      result = await real();
    }
    afterCall?.call(index, calls.isEmpty ? verb : calls.last);
    return result;
  }

  @override
  Future<DriveResult<String>> findOrCreateFolder(String token, {bool create = true}) =>
      _wrap('folder', () => super.findOrCreateFolder(token, create: create));

  @override
  Future<DriveResult<List<DriveBackupFile>>> listBackups(String token, String folderId) =>
      _wrap('list', () => super.listBackups(token, folderId));

  @override
  Future<DriveResult<Uint8List>> download(String token, String fileId) =>
      _wrap('download', () => super.download(token, fileId));

  @override
  Future<DriveResult<DriveBackupFile>> upload(
    String token, {
    required String folderId,
    required String name,
    required String content,
    String? existingFileId,
  }) =>
      _wrap(
        'upload',
        () => super.upload(
          token,
          folderId: folderId,
          name: name,
          content: content,
          existingFileId: existingFileId,
        ),
      );

  @override
  Future<DriveResult<void>> delete(String token, String fileId) =>
      _wrap('delete', () => super.delete(token, fileId));
}

/// Device settings storage that can run a hook around reads and writes, and
/// that can be made to fail.
class HookedSettingsStore extends MemorySettingsStore {
  void Function(String key)? afterRead;
  void Function(String key)? afterWrite;
  bool failWrites = false;

  @override
  Future<String?> read(String key) async {
    final value = await super.read(key);
    afterRead?.call(key);
    return value;
  }

  @override
  Future<void> write(String key, String value) async {
    if (failWrites) throw StateError('storage unavailable');
    await super.write(key, value);
    afterWrite?.call(key);
  }
}

/// One signed-in device at the service level: an account's records in
/// memory, its own settings, and a Drive that may be shared with another
/// [Device].
class Device {
  Device({
    HookedDrive? drive,
    FakeSource? source,
    String? token = fakeToken,
    HookedSettingsStore? store,
    DateTime? now,
    Duration debounce = const Duration(seconds: 20),
  })  : drive = drive ?? HookedDrive(),
        source = source ?? FakeSource(),
        store = store ?? HookedSettingsStore(),
        now = now ?? DateTime(2026, 12, 24, 14, 5),
        auth = FakeDriveAuth(token: token, now: now ?? DateTime(2026, 12, 24, 14, 5)) {
    session = DriveSession(auth: auth, client: this.drive)..switchAccount(this.source.ownerId);
    if (token != null) auth.acceptToken(token);
    settings = DeviceSettings(this.store);
    tombstones = TombstoneLog(settings, clock: () => this.now);
    backup = BackupService(
      session: session,
      source: this.source,
      settings: settings,
      tombstones: tombstones,
      debounce: debounce,
      clock: () => this.now,
    );
    restore = RestoreService(
      session: session,
      source: this.source,
      settings: settings,
      tombstones: tombstones,
    );
  }

  final HookedDrive drive;
  final FakeSource source;
  final HookedSettingsStore store;
  final FakeDriveAuth auth;
  DateTime now;
  late final DriveSession session;
  late final DeviceSettings settings;
  late final TombstoneLog tombstones;
  late final BackupService backup;
  late final RestoreService restore;

  BackupStatus get status => backup.status.value;
  BackupPhase get phase => status.phase;

  /// Moves this device's clock, and its token's clock with it.
  void advance(Duration by) {
    now = now.add(by);
    auth.now = auth.now.add(by);
  }

  /// What the app does on sign-out.
  void signOut() {
    source.ownerId = null;
    session.switchAccount(null);
    backup.accountChanged();
    restore.accountChanged();
  }

  /// What the app does when another account signs in on this device.
  void signInAs(String ownerId, {String? token}) {
    source.ownerId = ownerId;
    session.switchAccount(ownerId);
    backup.accountChanged();
    restore.accountChanged();
    if (token != null) auth.acceptToken(token);
  }

  /// Deletes a meal the way the app does: from the account, then noted.
  Future<void> deleteMeal(String id) async {
    source.meals.removeWhere((m) => m.id == id);
    await backup.noteDeleted(BackupCollection.meals, id);
  }

  BackupSnapshot? decoded(String name) {
    final content = drive.contentOf(name);
    return content == null ? null : BackupCodec.decode(content).snapshot;
  }

  BackupSnapshot latest() => decoded(latestFile)!;
}

/// Meals with distinct ids and times, newest last.
List<MealEntry> manyMeals(int count, {String owner = sampleOwner, int startDay = 1}) => [
      for (var i = 0; i < count; i++)
        sampleMeal(
          'n${i.toString().padLeft(5, '0')}',
          owner: owner,
          dateKey: InputSanitizer.formatDateKey(DateTime.utc(2026, 1, startDay + i ~/ 6)),
          loggedAt: DateTime.utc(2026, 1, startDay + i ~/ 6, 1 + i % 6).toIso8601String(),
        ),
    ];

/// The ids in [records], sorted, to compare two accounts or two backups.
List<String> sortedIds(Iterable<MealEntry> records) => [for (final r in records) r.id]..sort();

/// A photo data URL of exactly [chars] characters that passes the app's
/// own check. Not a real image.
String samplePhotoUrl(int chars) {
  const head = 'data:image/jpeg;base64,';
  return '$head${'A' * (chars - head.length)}';
}

/// A stand-in for Health Connect's write side. It behaves like Health
/// Connect: one record per client record id, replaced only by a higher
/// version.
class RecordingHealthWriter implements HealthWriter {
  RecordingHealthWriter({this.supported = true, this.access = HealthWriteAccess.granted});

  bool supported;

  /// What the person answers when asked for permission.
  HealthWriteAccess access;

  /// False once the person has revoked the permission in system settings.
  bool permitted = true;
  bool throwOnWrite = false;

  /// When set, every write waits for this.
  Completer<void>? gate;

  int accessRequests = 0;
  final Map<String, MealHealthRecord> meals = {};
  final Map<String, HydrationHealthRecord> water = {};
  final List<String> calls = [];

  @override
  bool get isSupported => supported;

  @override
  Future<HealthWriteAccess> requestWriteAccess() async {
    accessRequests++;
    if (!supported) return HealthWriteAccess.unsupported;
    if (access == HealthWriteAccess.granted) permitted = true;
    return access;
  }

  Future<bool> _begin(String call) async {
    calls.add(call);
    await gate?.future;
    if (throwOnWrite) throw StateError('health store crashed');
    return permitted;
  }

  @override
  Future<bool> writeMeal(MealHealthRecord record) async {
    if (!await _begin('writeMeal ${record.clientRecordId}')) return false;
    final existing = meals[record.clientRecordId];
    if (existing == null || record.clientRecordVersion > existing.clientRecordVersion) {
      meals[record.clientRecordId] = record;
    }
    return true;
  }

  @override
  Future<bool> deleteMeal(String clientRecordId) async {
    if (!await _begin('deleteMeal $clientRecordId')) return false;
    return meals.remove(clientRecordId) != null;
  }

  @override
  Future<bool> writeHydration(HydrationHealthRecord record) async {
    if (!await _begin('writeHydration ${record.clientRecordId}')) return false;
    final existing = water[record.clientRecordId];
    if (existing == null || record.clientRecordVersion > existing.clientRecordVersion) {
      water[record.clientRecordId] = record;
    }
    return true;
  }

  @override
  Future<bool> deleteHydration(String clientRecordId) async {
    if (!await _begin('deleteHydration $clientRecordId')) return false;
    return water.remove(clientRecordId) != null;
  }
}

/// A stand-in for Health Connect's active energy with a settable answer.
class ScriptedEnergyReader implements ActiveEnergyReader {
  ScriptedEnergyReader({
    this.isSupported = true,
    this.access = ActiveEnergyAccess.granted,
    this.accessAfterRequest = ActiveEnergyAccess.granted,
    this.kcal = 320,
  });

  @override
  bool isSupported;
  ActiveEnergyAccess access;
  ActiveEnergyAccess accessAfterRequest;

  /// What a read answers; null is a failed read.
  double? kcal;

  /// When set, a read waits for this.
  Completer<void>? gate;

  /// When set, the permission check waits for this.
  Completer<void>? accessGate;

  final List<({DateTime start, DateTime end})> reads = [];
  int checks = 0;
  int requests = 0;

  @override
  Future<ActiveEnergyAccess> checkAccess() async {
    checks++;
    await accessGate?.future;
    return isSupported ? access : ActiveEnergyAccess.unsupported;
  }

  @override
  Future<ActiveEnergyAccess> requestAccess() async {
    requests++;
    return access = accessAfterRequest;
  }

  @override
  Future<double?> readKcal(DateTime start, DateTime end) async {
    reads.add((start: start, end: end));
    final answer = kcal;
    await gate?.future;
    return answer;
  }
}

/// The body-measurement sync answering at once that there is nothing.
class NoBodySync extends HealthConnectService {
  @override
  Future<HealthSyncOutcome> syncFromGoogleHealth({
    required String ownerId,
    required UserProfile currentProfile,
    double? lastKnownWeightKg,
  }) async =>
      const HealthSyncOutcome(success: false, message: 'Nothing to sync.');
}

http.Client _noNetwork() => MockClient((request) async => http.Response('{}', 503));

/// The app's own store with cloud sync off (one local account) and every
/// outside service faked. Two of these sharing one [drive] stand in for two
/// phones.
NutritionStore appStore({
  FakeDrive? drive,
  FakeDriveAuth? auth,
  LocalSettingsStore? settings,
  HealthWriter? health,
  ActiveEnergyReader? energy,
  LocalSecretStore? secrets,
  Duration debounce = const Duration(seconds: 20),
}) {
  final store = NutritionStore(
    enableFirebase: false,
    foodDb: FoodDatabaseService(client: _noNetwork()),
    photoAnalyzer: MealPhotoAnalyzerService(
      client: _noNetwork(),
      apiBaseUrl: 'https://acceptance.invalid',
      secretStore: secrets ?? MemorySecretStore(),
    ),
    healthConnect: NoBodySync(),
    healthWriter: health ?? RecordingHealthWriter(),
    activeEnergyReader: energy ?? ScriptedEnergyReader(),
    settingsStore: settings ?? MemorySettingsStore(),
    driveAuth: auth ?? FakeDriveAuth(token: fakeToken),
    driveClient: drive ?? FakeDrive(),
    backupDebounce: debounce,
  );
  addTearDown(store.dispose);
  return store;
}

FoodItem bowl({double calories = 400, String name = 'Sample Bowl'}) => FoodItem(
      id: 'sample_food',
      name: name,
      source: FoodSource.custom,
      servingLabel: '1 bowl',
      calories: calories,
      proteinG: 20,
      carbsG: 50,
      fatG: 10,
    );

/// Lets the app's un-awaited follow-up work (health writes, deletions
/// noted, status updates) finish.
Future<void> settle([int turns = 20]) async {
  for (var i = 0; i < turns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Runs [body] and returns every line it printed, through `print` or
/// `debugPrint`.
Future<List<String>> capturePrints(Future<void> Function() body) async {
  final lines = <String>[];
  await runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) => lines.add(line),
    ),
  );
  return lines;
}

/// A backup file as text, built from [edit]ed JSON with a checksum that
/// matches: what someone who knows the format could craft.
String crafted(BackupSnapshot base, void Function(Map<String, dynamic> file) edit) {
  final file = decodedFile(base);
  edit(file);
  return resigned(file);
}

/// The first map in a list of a decoded backup file.
Map<String, dynamic> firstOf(Map<String, dynamic> file, String list) =>
    (file[list] as List).first as Map<String, dynamic>;

Uint8List bytesOf(String text) => Uint8List.fromList(utf8.encode(text));
