import 'dart:convert';

import '../../models/nutrition_models.dart';
import 'backup_snapshot.dart';
import 'canonical_json.dart';
import 'crc32.dart';

/// Why a backup file was refused. A refused file is refused whole: nothing
/// from it is ever used.
enum BackupDecodeFailure {
  /// Larger than [BackupCodec.maxBytes].
  tooLarge,

  /// Not JSON text: empty, truncated, or some other kind of file.
  notJson,

  /// JSON, but not this app's backup: missing or extra keys, wrong types,
  /// impossible dates, repeated ids.
  wrongShape,

  /// Written by a version of the app this one cannot read.
  wrongSchemaVersion,

  /// The counts in the file do not match the records in it.
  countsMismatch,

  /// The contents do not match the checksum: the file was damaged or edited.
  badChecksum,
}

class BackupDecodeResult {
  const BackupDecodeResult.ok(BackupSnapshot this.snapshot) : failure = null;
  const BackupDecodeResult.refused(BackupDecodeFailure this.failure) : snapshot = null;

  final BackupSnapshot? snapshot;
  final BackupDecodeFailure? failure;

  bool get ok => snapshot != null;
}

/// Reads and writes the versioned JSON backup file.
///
/// ```text
/// { schemaVersion, createdAtUtc, app, counts, profile, meals, hydration,
///   bodyMetrics, savedFoods, deleted: [{collection, id, deletedAtUtc}],
///   checksum }
/// ```
///
/// `checksum` is the CRC-32 of every other key in canonical form
/// ([CanonicalJson]).
class BackupCodec {
  BackupCodec._();

  static const int schemaVersion = 1;
  static const String appId = 'the-wong-nutrition';

  /// Files larger than this are refused unread, and never written.
  static const int maxBytes = 20 * 1024 * 1024;

  /// Meal thumbnails are included newest first until they add up to this
  /// many characters, or less when the records themselves leave less room
  /// under [maxBytes]; older meals are saved without their photo.
  static const int photoBudgetChars = 14 * 1024 * 1024;

  /// The most records one list may hold, when writing and when reading.
  static const int maxRecordsPerList = 100000;
  static const int _maxIdLength = 256;

  static const List<String> _topLevelKeys = [
    'schemaVersion',
    'createdAtUtc',
    'app',
    'counts',
    'profile',
    'meals',
    'hydration',
    'bodyMetrics',
    'savedFoods',
    'deleted',
    'checksum',
  ];
  static const List<String> _countKeys = [
    'meals',
    'hydration',
    'bodyMetrics',
    'savedFoods',
    'deleted',
  ];

  static const _Shape _mealShape = _Shape(
    strings: {
      'id', 'ownerId', 'dateKey', 'mealType', 'foodName', 'brand', 'source',
      'barcode', 'servingLabel', 'photoDataUrl', 'loggedAt', //
    },
    numbers: {
      'servings', 'calories', 'proteinG', 'carbsG', 'fatG', 'fiberG', 'sugarG',
      'sodiumMg', //
    },
    dates: {'dateKey'},
    times: {'loggedAt'},
  );
  static const _Shape _hydrationShape = _Shape(
    strings: {'dateKey', 'updatedAt'},
    numbers: {'waterMl'},
    dates: {'dateKey'},
    optionalTimes: {'updatedAt'},
  );
  static const _Shape _bodyMetricShape = _Shape(
    strings: {'id', 'ownerId', 'dateKey', 'source', 'recordedAt'},
    numbers: {
      'weightKg', 'bodyFatPct', 'leanBodyMassKg', 'bmi', 'bmrKcal', 'heightCm',
      'activeCaloriesKcal', 'steps', //
    },
    dates: {'dateKey'},
    times: {'recordedAt'},
  );
  static const _Shape _savedFoodShape = _Shape(
    strings: {'id', 'name', 'brand', 'barcode', 'source', 'category', 'servingLabel'},
    numbers: {
      'servingGrams', 'calories', 'proteinG', 'carbsG', 'fatG', 'fiberG',
      'sugarG', 'sodiumMg', //
    },
  );
  static const _Shape _profileShape = _Shape(
    strings: {'ownerId', 'displayName', 'email', 'fitnessGoalMode', 'updatedAt'},
    numbers: {
      'targetWeightKg', 'dailyCalorieGoal', 'dailyProteinGoal', 'dailyCarbsGoal',
      'dailyFatGoal', 'dailyWaterMlGoal', 'dailyStepsGoal', 'weeklyCalorieGoal',
      'weeklyProteinGoal', 'weeklyCarbsGoal', 'weeklyFatGoal',
      'warningThresholdPct', 'reminderHour', //
    },
    bools: {
      'alertOnCaloriesExceeded', 'alertOnProteinExceeded', 'alertOnCarbsExceeded',
      'alertOnFatExceeded', 'alertOnWeeklyExceeded', 'reminderEnabled',
      'healthConnectAutoAdapt', //
    },
    times: {'updatedAt'},
  );

  /// The backup file for [snapshot], with its checksum, or null when the
  /// records alone, with every photo left out, make a file this app would
  /// refuse to read: longer than [maxBytes] or with a list longer than
  /// [maxRecordsPerList]. A file that [decode] refuses is never returned.
  static String? tryEncode(BackupSnapshot snapshot) {
    final lists = [
      snapshot.meals,
      snapshot.hydration,
      snapshot.bodyMetrics,
      snapshot.savedFoods,
    ];
    if (lists.any((list) => list.length > maxRecordsPerList) ||
        snapshot.deleted.length > BackupSnapshot.maxTombstones) {
      return null;
    }
    final bare = _payload(snapshot, photoBudget: 0);
    final room = maxBytes - _signedLength(bare);
    if (room < 0) return null;
    final text = _sign(
      room == 0
          ? bare
          : _payload(snapshot, photoBudget: room < photoBudgetChars ? room : photoBudgetChars),
    );
    // A photo is plain base64 text, one byte a character. Should one ever
    // hold a character that takes more room, the file goes without photos.
    return utf8.encode(text).length <= maxBytes ? text : _sign(bare);
  }

  /// [tryEncode] for a snapshot that is known to fit.
  static String encode(BackupSnapshot snapshot) =>
      tryEncode(snapshot) ?? (throw StateError('The records do not fit in one backup.'));

  /// The checksum of a backup's contents: every key except `checksum`.
  static String checksumOf(Map<String, dynamic> payload) =>
      Crc32.hexOf(utf8.encode(CanonicalJson.encode(payload)));

  static String _sign(Map<String, dynamic> payload) =>
      jsonEncode({...payload, 'checksum': checksumOf(payload)});

  /// How many bytes [_sign] makes of [payload], without working out the
  /// checksum (always [Crc32.hexLength] characters).
  static int _signedLength(Map<String, dynamic> payload) =>
      utf8.encode(jsonEncode({...payload, 'checksum': ''})).length + Crc32.hexLength;

  /// Every key of the file except `checksum`. Meal photos are kept newest
  /// first while they fit in [photoBudget] characters.
  static Map<String, dynamic> _payload(BackupSnapshot snapshot, {required int photoBudget}) {
    final meals = <Map<String, dynamic>>[];
    final newestFirst = [...snapshot.meals]
      ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));
    for (final meal in newestFirst) {
      final map = {'id': meal.id, ...meal.toMap()};
      final photoChars = (map['photoDataUrl'] as String).length;
      if (photoChars > photoBudget) {
        map['photoDataUrl'] = '';
      } else {
        photoBudget -= photoChars;
      }
      meals.add(map);
    }
    final savedFoods = [
      for (final food in snapshot.savedFoods)
        // The owner and the write time are not part of a saved food.
        {'id': food.id, ...food.toCustomFoodMap('')}
          ..remove('ownerId')
          ..remove('createdAt'),
    ];
    return {
      'schemaVersion': schemaVersion,
      'createdAtUtc': snapshot.createdAtUtc,
      'app': appId,
      'counts': {
        'meals': meals.length,
        'hydration': snapshot.hydration.length,
        'bodyMetrics': snapshot.bodyMetrics.length,
        'savedFoods': savedFoods.length,
        'deleted': snapshot.deleted.length,
      },
      'profile': snapshot.profile?.toMap(),
      'meals': meals,
      'hydration': [for (final day in snapshot.hydration) day.toMap()],
      'bodyMetrics': [
        for (final metric in snapshot.bodyMetrics) {'id': metric.id, ...metric.toMap()},
      ],
      'savedFoods': savedFoods,
      'deleted': [for (final tombstone in snapshot.deleted) tombstone.toMap()],
    };
  }

  /// Reads a downloaded backup file.
  static BackupDecodeResult decodeBytes(List<int> bytes) {
    if (bytes.length > maxBytes) {
      return const BackupDecodeResult.refused(BackupDecodeFailure.tooLarge);
    }
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      return const BackupDecodeResult.refused(BackupDecodeFailure.notJson);
    }
    return decode(text);
  }

  /// Reads backup text. Every check must pass or the whole file is refused.
  static BackupDecodeResult decode(String text) {
    if (text.length > maxBytes) {
      return const BackupDecodeResult.refused(BackupDecodeFailure.tooLarge);
    }
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      return const BackupDecodeResult.refused(BackupDecodeFailure.notJson);
    }
    final failure = _validate(root);
    if (failure != null) return BackupDecodeResult.refused(failure);
    return BackupDecodeResult.ok(_read(root as Map<String, dynamic>));
  }

  static BackupDecodeFailure? _validate(Object? root) {
    const wrongShape = BackupDecodeFailure.wrongShape;
    if (root is! Map<String, dynamic>) return wrongShape;
    final version = root['schemaVersion'];
    if (version is! num) return wrongShape;
    if (version != schemaVersion) return BackupDecodeFailure.wrongSchemaVersion;
    if (!_hasExactly(root, _topLevelKeys)) return wrongShape;
    if (root['app'] != appId) return wrongShape;
    final createdAt = root['createdAtUtc'];
    if (createdAt is! String || BackupTime.parse(createdAt) == null) return wrongShape;
    final checksum = root['checksum'];
    if (checksum is! String) return wrongShape;

    final profile = root['profile'];
    if (profile != null && !_profileShape.matches(profile)) return wrongShape;
    if (!_isListOf(root['meals'], _mealShape, idKey: 'id') ||
        !_isListOf(root['hydration'], _hydrationShape, idKey: 'dateKey') ||
        !_isListOf(root['bodyMetrics'], _bodyMetricShape, idKey: 'id') ||
        !_isListOf(root['savedFoods'], _savedFoodShape, idKey: 'id')) {
      return wrongShape;
    }
    final deleted = root['deleted'];
    if (deleted is! List ||
        deleted.length > BackupSnapshot.maxTombstones ||
        deleted.any((item) => BackupTombstone.tryParse(item) == null)) {
      return wrongShape;
    }

    final counts = root['counts'];
    if (counts is! Map<String, dynamic> || !_hasExactly(counts, _countKeys)) {
      return wrongShape;
    }
    for (final key in _countKeys) {
      final count = counts[key];
      if (count is! num) return wrongShape;
      if (count != (root[key] as List).length) return BackupDecodeFailure.countsMismatch;
    }

    final payload = {...root}..remove('checksum');
    if (checksumOf(payload) != checksum) return BackupDecodeFailure.badChecksum;
    return null;
  }

  /// Builds the snapshot from a validated file. Every record goes through
  /// its model's `fromMap`, so the documented bounds apply to restored data
  /// exactly as they do to data read from the cloud.
  static BackupSnapshot _read(Map<String, dynamic> root) {
    List<Map<String, dynamic>> maps(String key) =>
        (root[key] as List).cast<Map<String, dynamic>>();
    final profile = root['profile'] as Map<String, dynamic>?;
    return BackupSnapshot(
      createdAtUtc: root['createdAtUtc'] as String,
      profile: profile == null ? null : UserProfile.fromMap(profile),
      meals: [
        for (final map in maps('meals')) MealEntry.fromMap(map['id'] as String, map),
      ],
      hydration: [for (final map in maps('hydration')) HydrationRecord.fromMap(map)],
      bodyMetrics: [
        for (final map in maps('bodyMetrics')) BodyMetric.fromMap(map['id'] as String, map),
      ],
      savedFoods: [
        for (final map in maps('savedFoods'))
          FoodItem.fromCustomFoodMap(map['id'] as String, map),
      ],
      deleted: [
        for (final item in root['deleted'] as List) BackupTombstone.tryParse(item)!,
      ],
      checksum: root['checksum'] as String,
    );
  }

  static bool _hasExactly(Map<String, dynamic> map, List<String> keys) =>
      map.length == keys.length && keys.every(map.containsKey);

  static bool _isListOf(Object? value, _Shape shape, {required String idKey}) {
    if (value is! List || value.length > maxRecordsPerList) return false;
    final ids = <String>{};
    for (final item in value) {
      if (!shape.matches(item)) return false;
      final id = (item as Map<String, dynamic>)[idKey] as String;
      if (id.isEmpty || id.length > _maxIdLength || !ids.add(id)) return false;
    }
    return true;
  }
}

/// The exact keys one kind of record has, and the type of each.
class _Shape {
  const _Shape({
    required this.strings,
    this.numbers = const {},
    this.bools = const {},
    this.dates = const {},
    this.times = const {},
    this.optionalTimes = const {},
  });

  final Set<String> strings;
  final Set<String> numbers;
  final Set<String> bools;

  /// String keys that must hold a real calendar date, YYYY-MM-DD.
  final Set<String> dates;

  /// String keys that must hold a readable timestamp.
  final Set<String> times;

  /// String keys that hold a readable timestamp or nothing.
  final Set<String> optionalTimes;

  bool matches(Object? value) {
    if (value is! Map<String, dynamic>) return false;
    if (value.length != strings.length + numbers.length + bools.length) return false;
    if (!strings.every((key) => value[key] is String) ||
        !numbers.every((key) => _isFiniteNumber(value[key])) ||
        !bools.every((key) => value[key] is bool)) {
      return false;
    }
    if (!dates.every((key) => _isRealDate(value[key] as String))) return false;
    if (!times.every((key) => BackupTime.parse(value[key] as String) != null)) return false;
    return optionalTimes.every((key) {
      final time = value[key] as String;
      return time.isEmpty || BackupTime.parse(time) != null;
    });
  }

  static bool _isFiniteNumber(Object? value) => value is num && value.isFinite;

  /// Whether [raw] survives the app's own date check unchanged. A bad date
  /// would otherwise be replaced with today's.
  static bool _isRealDate(String raw) =>
      InputSanitizer.sanitizeDateKey(raw, fallbackDate: DateTime.utc(1)) == raw;
}
