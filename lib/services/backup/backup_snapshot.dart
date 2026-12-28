import '../../models/nutrition_models.dart';

/// The collections a backup holds, by their Firestore names.
class BackupCollection {
  BackupCollection._();

  static const String meals = 'mealEntries';
  static const String hydration = 'hydrationLogs';
  static const String bodyMetrics = 'bodyMetrics';
  static const String savedFoods = 'customFoods';

  static const Set<String> all = {meals, hydration, bodyMetrics, savedFoods};
}

/// Timestamps in a backup are compared in UTC. A timestamp written without a
/// zone is read as UTC, never as the device's local time.
class BackupTime {
  BackupTime._();

  static DateTime? parse(String? raw) {
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) return null;
    if (parsed.isUtc) return parsed;
    return DateTime.utc(
      parsed.year,
      parsed.month,
      parsed.day,
      parsed.hour,
      parsed.minute,
      parsed.second,
      parsed.millisecond,
      parsed.microsecond,
    );
  }

  /// How far ahead of the backup's own time a record in it may be stamped
  /// and still be believed. Two phones' clocks do not agree exactly, and a
  /// time that lost its zone on the way is off by up to 14 hours.
  static const Duration clockSkewAllowance = Duration(days: 1);

  /// Whether [candidate] is strictly later than [current]. When either time
  /// cannot be read the answer is no, so in doubt the current value stays.
  ///
  /// With [writtenAt], the time of the backup [candidate] came from, a
  /// [candidate] stamped more than [clockSkewAllowance] after it is not
  /// believed either: a backup cannot hold a change made after it was
  /// written.
  static bool isLater(String? candidate, String? current, {String? writtenAt}) {
    final a = parse(candidate);
    final b = parse(current);
    if (a == null || b == null || !a.isAfter(b)) return false;
    if (writtenAt == null) return true;
    final limit = parse(writtenAt)?.add(clockSkewAllowance);
    return limit != null && !a.isAfter(limit);
  }
}

/// One day's water total.
class HydrationRecord {
  const HydrationRecord({
    required this.dateKey,
    required this.waterMl,
    required this.updatedAt,
  });

  final String dateKey;
  final int waterMl;

  /// ISO-8601 UTC time of the last change, or '' when it is not known.
  final String updatedAt;

  Map<String, dynamic> toMap() => {
        'dateKey': dateKey,
        'waterMl': InputSanitizer.clampInt(waterMl, 0, 20000),
        'updatedAt': InputSanitizer.cleanText(updatedAt, maxLength: 64),
      };

  factory HydrationRecord.fromMap(Map<String, dynamic> map) => HydrationRecord(
        dateKey: InputSanitizer.sanitizeDateKey(map['dateKey'] as String?),
        waterMl: InputSanitizer.clampInt(map['waterMl'] as num?, 0, 20000),
        updatedAt: InputSanitizer.cleanText(map['updatedAt'] as String?, maxLength: 64),
      );
}

/// A record deleted in the app, kept so a restore never brings it back.
class BackupTombstone {
  const BackupTombstone({
    required this.collection,
    required this.id,
    required this.deletedAtUtc,
  });

  final String collection;
  final String id;
  final String deletedAtUtc;

  String get key => keyFor(collection, id);

  static String keyFor(String collection, String id) => '$collection/$id';

  /// The key under which the deletion of [ownerId]'s water total of
  /// [dateKey] is recorded.
  static String hydrationKeyFor(String ownerId, String dateKey) =>
      keyFor(BackupCollection.hydration, '${ownerId}_$dateKey');

  Map<String, dynamic> toMap() => {
        'collection': collection,
        'id': id,
        'deletedAtUtc': deletedAtUtc,
      };

  /// Reads one tombstone, or null when [raw] is not a well-formed one.
  static BackupTombstone? tryParse(Object? raw) {
    if (raw is! Map || raw.length != 3) return null;
    final collection = raw['collection'];
    final id = raw['id'];
    final deletedAt = raw['deletedAtUtc'];
    if (collection is! String || id is! String || deletedAt is! String) return null;
    if (!BackupCollection.all.contains(collection)) return null;
    if (id.isEmpty || id.length > 256) return null;
    if (BackupTime.parse(deletedAt) == null || deletedAt.length > 64) return null;
    return BackupTombstone(collection: collection, id: id, deletedAtUtc: deletedAt);
  }
}

/// Everything one backup file holds.
class BackupSnapshot {
  const BackupSnapshot({
    required this.createdAtUtc,
    required this.profile,
    required this.meals,
    required this.hydration,
    required this.bodyMetrics,
    required this.savedFoods,
    required this.deleted,
    this.checksum = '',
  });

  /// The newest deletions are kept, up to this many.
  static const int maxTombstones = 2000;

  final String createdAtUtc;

  /// Null when the account had no saved profile.
  final UserProfile? profile;
  final List<MealEntry> meals;
  final List<HydrationRecord> hydration;
  final List<BodyMetric> bodyMetrics;
  final List<FoodItem> savedFoods;
  final List<BackupTombstone> deleted;

  /// Set by the codec: on a decoded snapshot, the checksum the file carried.
  final String checksum;

  Set<String> get deletedKeys => {for (final t in deleted) t.key};

  /// [older] and [newer] as one list: one entry per record (the later
  /// deletion time wins), oldest first, cut to the newest [maxTombstones].
  static List<BackupTombstone> mergeTombstones(
    List<BackupTombstone> older,
    List<BackupTombstone> newer,
  ) {
    final byKey = <String, BackupTombstone>{};
    for (final tombstone in [...older, ...newer]) {
      final existing = byKey[tombstone.key];
      if (existing == null ||
          BackupTime.isLater(tombstone.deletedAtUtc, existing.deletedAtUtc)) {
        byKey[tombstone.key] = tombstone;
      }
    }
    final merged = byKey.values.toList()
      ..sort((a, b) {
        final byTime = (BackupTime.parse(a.deletedAtUtc) ?? _epoch)
            .compareTo(BackupTime.parse(b.deletedAtUtc) ?? _epoch);
        return byTime != 0 ? byTime : a.key.compareTo(b.key);
      });
    return merged.length > maxTombstones
        ? merged.sublist(merged.length - maxTombstones)
        : merged;
  }

  static final DateTime _epoch = DateTime.utc(1970);
}
