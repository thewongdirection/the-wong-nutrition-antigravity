// Fakes and sample records shared by the backup and restore tests.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_data_source.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/drive_auth.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';

const sampleOwner = 'owner1';

MealEntry sampleMeal(
  String suffix, {
  String owner = sampleOwner,
  String dateKey = '2026-12-20',
  String loggedAt = '2026-12-20T04:00:00.000Z',
  double calories = 500,
  String photoDataUrl = '',
}) => MealEntry(
  id: '${owner}_meal_$suffix',
  ownerId: owner,
  dateKey: dateKey,
  mealType: MealType.lunch,
  foodName: 'Chicken Rice',
  source: FoodSource.sgFoodId,
  servingLabel: '1 plate',
  servings: 1,
  calories: calories,
  proteinG: 25,
  carbsG: 60,
  fatG: 15,
  photoDataUrl: photoDataUrl,
  loggedAt: loggedAt,
);

BodyMetric sampleMetric(
  String suffix, {
  String owner = sampleOwner,
  String dateKey = '2026-12-20',
  String recordedAt = '2026-12-20T01:00:00.000Z',
  double weightKg = 70,
}) => BodyMetric(
  id: '${owner}_bm_$suffix',
  ownerId: owner,
  dateKey: dateKey,
  weightKg: weightKg,
  source: 'manual',
  recordedAt: recordedAt,
);

FoodItem sampleFood(String suffix, {String owner = sampleOwner}) => FoodItem(
  id: '${owner}_food_$suffix',
  name: 'Oat Bar $suffix',
  source: FoodSource.custom,
  servingLabel: '1 bar',
  calories: 180,
  proteinG: 6,
  carbsG: 24,
  fatG: 7,
);

HydrationRecord sampleWater(
  String dateKey,
  int ml, {
  String updatedAt = '2026-12-20T05:00:00.000Z',
}) => HydrationRecord(dateKey: dateKey, waterMl: ml, updatedAt: updatedAt);

UserProfile sampleProfile({String updatedAt = '2026-12-01T00:00:00.000Z'}) =>
    UserProfile.defaults(ownerId: sampleOwner).copyWith(updatedAt: updatedAt);

BackupSnapshot sampleSnapshot({
  UserProfile? profile,
  List<MealEntry> meals = const [],
  List<HydrationRecord> hydration = const [],
  List<BodyMetric> bodyMetrics = const [],
  List<FoodItem> savedFoods = const [],
  List<BackupTombstone> deleted = const [],
  String createdAtUtc = '2026-12-24T06:00:00.000Z',
}) => BackupSnapshot(
  createdAtUtc: createdAtUtc,
  profile: profile,
  meals: meals,
  hydration: hydration,
  bodyMetrics: bodyMetrics,
  savedFoods: savedFoods,
  deleted: deleted,
);

/// The decoded form of a backup file, for tests that tamper with one.
Map<String, dynamic> decodedFile(BackupSnapshot snapshot) =>
    jsonDecode(BackupCodec.encode(snapshot)) as Map<String, dynamic>;

/// [file] as text with a checksum that matches its (possibly edited) contents.
String resigned(Map<String, dynamic> file) {
  final payload = {...file}..remove('checksum');
  return jsonEncode({...payload, 'checksum': BackupCodec.checksumOf(payload)});
}

class FakeClock {
  FakeClock(this.now);
  DateTime now;
}

/// A Drive token holder with a settable clock and a scripted reconnect.
class FakeDriveAuth extends DriveTokenHolder {
  FakeDriveAuth._(this.supported, this._clock, String? token)
    : super(clock: () => _clock.now) {
    if (token != null) acceptToken(token);
  }

  factory FakeDriveAuth({bool supported = true, String? token, DateTime? now}) =>
      FakeDriveAuth._(supported, FakeClock(now ?? DateTime(2026, 12, 24, 14, 5)), token);

  final bool supported;
  final FakeClock _clock;

  DateTime get now => _clock.now;
  set now(DateTime value) => _clock.now = value;
  DriveConnectResult reconnectResult = DriveConnectResult.connected;
  String tokenOnReconnect = 'token-2';
  int reconnects = 0;

  @override
  bool get isSupported => supported;

  @override
  Future<DriveConnectResult> reconnect() async {
    reconnects++;
    if (reconnectResult == DriveConnectResult.connected) acceptToken(tokenOnReconnect);
    return reconnectResult;
  }
}

/// An in-memory Google Drive holding one app folder.
class FakeDrive implements DriveBackupClient {
  String? folderId;
  final Map<String, ({String name, String content})> files = {};

  /// Every call made, as "verb name-or-id".
  final List<String> calls = [];

  /// The tokens each call was made with.
  final List<String> tokens = [];

  /// Fail the next call whose verb is a key here, once.
  final Map<String, DriveFailure> failNext = {};

  /// When set, every call waits for this before answering.
  Completer<void>? gate;

  int _nextId = 1;

  String put(String name, String content) {
    folderId ??= 'folder1';
    final id = 'file${_nextId++}';
    files[id] = (name: name, content: content);
    return id;
  }

  String? idOf(String name) =>
      files.entries.where((e) => e.value.name == name).map((e) => e.key).firstOrNull;

  String? contentOf(String name) => files[idOf(name)]?.content;

  List<String> get names => [for (final file in files.values) file.name]..sort();

  Future<DriveFailure?> _begin(String verb, String token, String what) async {
    calls.add('$verb $what');
    tokens.add(token);
    await gate?.future;
    return failNext.remove(verb);
  }

  @override
  Future<DriveResult<String>> findOrCreateFolder(String token, {bool create = true}) async {
    final failure = await _begin('folder', token, create ? 'create' : 'find');
    if (failure != null) return DriveResult.failed(failure);
    if (folderId == null && !create) return const DriveResult.failed(DriveFailure.notFound);
    return DriveResult.ok(folderId ??= 'folder1');
  }

  @override
  Future<DriveResult<List<DriveBackupFile>>> listBackups(String token, String folderId) async {
    final failure = await _begin('list', token, folderId);
    if (failure != null) return DriveResult.failed(failure);
    return DriveResult.ok([
      for (final e in files.entries) DriveBackupFile(id: e.key, name: e.value.name),
    ]);
  }

  @override
  Future<DriveResult<Uint8List>> download(String token, String fileId) async {
    final failure = await _begin('download', token, files[fileId]?.name ?? fileId);
    if (failure != null) return DriveResult.failed(failure);
    final file = files[fileId];
    if (file == null) return const DriveResult.failed(DriveFailure.notFound);
    return DriveResult.ok(Uint8List.fromList(utf8.encode(file.content)));
  }

  @override
  Future<DriveResult<DriveBackupFile>> upload(
    String token, {
    required String folderId,
    required String name,
    required String content,
    String? existingFileId,
  }) async {
    final failure = await _begin('upload', token, name);
    if (failure != null) return DriveResult.failed(failure);
    final id = existingFileId ?? 'file${_nextId++}';
    files[id] = (name: name, content: content);
    return DriveResult.ok(DriveBackupFile(id: id, name: name));
  }

  @override
  Future<DriveResult<void>> delete(String token, String fileId) async {
    final failure = await _begin('delete', token, files[fileId]?.name ?? fileId);
    if (failure != null) return DriveResult.failed(failure);
    files.remove(fileId);
    return const DriveResult.ok(null);
  }
}

/// An account's records held in memory, with restore writes that can be
/// made to fail.
class FakeSource implements BackupDataSource {
  FakeSource({
    this.ownerId = sampleOwner,
    this.profile,
    List<MealEntry>? meals,
    List<HydrationRecord>? hydration,
    List<BodyMetric>? bodyMetrics,
    List<FoodItem>? savedFoods,
  }) : meals = [...?meals],
       hydration = [...?hydration],
       bodyMetrics = [...?bodyMetrics],
       savedFoods = [...?savedFoods];

  @override
  String? ownerId;

  @override
  bool hasAllRecords = true;

  UserProfile? profile;
  final List<MealEntry> meals;
  final List<HydrationRecord> hydration;
  final List<BodyMetric> bodyMetrics;
  final List<FoodItem> savedFoods;

  /// Every restore write, as "kind id".
  final List<String> writes = [];

  /// The write with this number (counting from 1) throws.
  int? failOnWrite;

  /// Runs before each write, for example to sign out part-way.
  void Function(int writeNumber)? beforeWrite;

  @override
  AccountRecords get records => AccountRecords(
    profile: profile,
    meals: List.of(meals),
    hydration: List.of(hydration),
    bodyMetrics: List.of(bodyMetrics),
    savedFoods: List.of(savedFoods),
  );

  void _write(String what) {
    final number = writes.length + 1;
    beforeWrite?.call(number);
    // Like the app's store: a restore write is refused once signed out.
    if (ownerId == null) throw StateError('Not signed in.');
    if (failOnWrite == number) {
      failOnWrite = null;
      throw StateError('write refused');
    }
    writes.add(what);
  }

  @override
  Future<void> restoreProfile(UserProfile restored) async {
    _write('profile');
    profile = restored;
  }

  @override
  Future<void> restoreMeal(MealEntry meal) async {
    _write('meal ${meal.id}');
    meals
      ..removeWhere((m) => m.id == meal.id)
      ..add(meal);
  }

  @override
  Future<void> restoreHydration(HydrationRecord day) async {
    _write('water ${day.dateKey}');
    hydration
      ..removeWhere((d) => d.dateKey == day.dateKey)
      ..add(day);
  }

  @override
  Future<void> restoreBodyMetric(BodyMetric metric) async {
    _write('metric ${metric.id}');
    bodyMetrics
      ..removeWhere((m) => m.id == metric.id)
      ..add(metric);
  }

  @override
  Future<void> restoreSavedFood(FoodItem food) async {
    _write('food ${food.id}');
    savedFoods
      ..removeWhere((f) => f.id == food.id)
      ..add(food);
  }
}
