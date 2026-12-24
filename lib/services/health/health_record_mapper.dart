import '../../models/nutrition_models.dart';
import '../backup/backup_snapshot.dart';

/// One meal as it is written to Health Connect.
class MealHealthRecord {
  const MealHealthRecord({
    required this.clientRecordId,
    required this.clientRecordVersion,
    required this.name,
    required this.mealType,
    required this.start,
    required this.end,
    required this.caloriesKcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  final String clientRecordId;
  final int clientRecordVersion;
  final String name;
  final MealType mealType;
  final DateTime start;
  final DateTime end;
  final double caloriesKcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
}

/// One day's water total as it is written to Health Connect.
class HydrationHealthRecord {
  const HydrationHealthRecord({
    required this.clientRecordId,
    required this.clientRecordVersion,
    required this.litres,
    required this.start,
    required this.end,
  });

  final String clientRecordId;
  final int clientRecordVersion;
  final double litres;
  final DateTime start;
  final DateTime end;

  /// The same record under another version.
  HydrationHealthRecord withVersion(int version) => HydrationHealthRecord(
        clientRecordId: clientRecordId,
        clientRecordVersion: version,
        litres: litres,
        start: start,
        end: end,
      );
}

/// Turns the app's records into Health Connect records.
///
/// Each record gets a client record id that is the same every time it is
/// written, so Health Connect replaces the record instead of adding a copy.
/// The id is the app's own record id without the account id in front,
/// because other apps with read access can see it.
class HealthRecordMapper {
  HealthRecordMapper._();

  static const String _prefix = 'twn_';

  static String mealRecordId(String mealId) {
    final cut = mealId.indexOf('_');
    return '$_prefix${cut < 0 ? mealId : mealId.substring(cut + 1)}';
  }

  static String hydrationRecordId(String dateKey) => '${_prefix}water_$dateKey';

  /// The Health Connect record for [meal], or null when its time cannot be
  /// read. A meal never changes after it is logged, so its version is fixed.
  static MealHealthRecord? meal(MealEntry meal) {
    final loggedAt = BackupTime.parse(meal.loggedAt)?.toLocal();
    final day = _startOfDay(meal.dateKey);
    if (loggedAt == null || day == null) return null;
    // A meal logged for another day is placed at midday of the day it
    // belongs to, not at the moment it was typed in.
    final sameDay = InputSanitizer.formatDateKey(loggedAt) == meal.dateKey;
    final start = sameDay ? loggedAt : day.add(const Duration(hours: 12));
    return MealHealthRecord(
      clientRecordId: mealRecordId(meal.id),
      clientRecordVersion: 1,
      name: meal.foodName,
      mealType: meal.mealType,
      start: start,
      end: start.add(const Duration(minutes: 1)),
      caloriesKcal: meal.calories,
      proteinG: meal.proteinG,
      carbsG: meal.carbsG,
      fatG: meal.fatG,
    );
  }

  /// The version for the next write of a day's water total. Health Connect
  /// ignores a write whose version is not higher than the one it holds, so
  /// the version is [fromClock] (the time of the change) unless that is not
  /// above [lastWritten], the version of the day's previous write: two
  /// changes in one millisecond, or a clock that was set back. Then it is
  /// one more than [lastWritten].
  static int nextVersion({required int? lastWritten, required int fromClock}) =>
      lastWritten == null || fromClock > lastWritten ? fromClock : lastWritten + 1;

  /// The Health Connect record for the water total of [dateKey], or null
  /// when the date cannot be read. The version is the time of the change;
  /// `HealthWriteService` raises it with [nextVersion] where needed, so a
  /// later total always replaces an earlier one.
  static HydrationHealthRecord? hydration({
    required String dateKey,
    required int waterMl,
    required DateTime changedAt,
  }) {
    final start = _startOfDay(dateKey);
    if (start == null) return null;
    final local = changedAt.toLocal();
    final sameDay = InputSanitizer.formatDateKey(local) == dateKey;
    final earliestEnd = start.add(const Duration(minutes: 1));
    final end = sameDay
        ? (local.isAfter(earliestEnd) ? local : earliestEnd)
        : start.add(const Duration(hours: 23, minutes: 59));
    return HydrationHealthRecord(
      clientRecordId: hydrationRecordId(dateKey),
      clientRecordVersion: changedAt.millisecondsSinceEpoch,
      litres: waterMl / 1000.0,
      start: start,
      end: end,
    );
  }

  /// Local midnight at the start of [dateKey], or null for a bad date.
  static DateTime? _startOfDay(String dateKey) {
    final parts = dateKey.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    final day = DateTime(y, m, d);
    return InputSanitizer.formatDateKey(day) == dateKey ? day : null;
  }
}
