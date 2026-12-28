import 'package:intl/intl.dart';

import 'backup_data_source.dart';
import 'backup_snapshot.dart';
import 'restore_service.dart';

/// Plain-language wording for records and dates, shared by the sign-in
/// notice, the restore sheet and the past-data sheet.
class AccountNotice {
  AccountNotice._();

  /// "3 Nov", or "3 Nov 2025" when [withYear] is set. Null for a bad date.
  static String? formatDay(String dateKey, {bool withYear = false}) {
    final day = DateTime.tryParse(dateKey);
    if (day == null) return null;
    return DateFormat(withYear ? 'd MMM y' : 'd MMM').format(day);
  }

  /// "from 3 Nov to 24 Dec", "from 24 Dec" for a single day, with years
  /// when the two days are in different years. Empty for bad dates.
  static String formatRange(String firstDateKey, String lastDateKey) {
    final differentYears = firstDateKey.length >= 4 &&
        lastDateKey.length >= 4 &&
        firstDateKey.substring(0, 4) != lastDateKey.substring(0, 4);
    final first = formatDay(firstDateKey, withYear: differentYears);
    final last = formatDay(lastDateKey, withYear: differentYears);
    if (first == null || last == null) return '';
    return first == last ? 'from $first' : 'from $first to $last';
  }

  static String count(int n, String singular, [String? plural]) =>
      '$n ${n == 1 ? singular : (plural ?? '${singular}s')}';

  /// A backup's time in local time, "24 Dec 2026 at 14:05". Empty for a
  /// time that cannot be read.
  static String backupTime(String createdAtUtc) {
    final time = BackupTime.parse(createdAtUtc)?.toLocal();
    if (time == null) return '';
    return '${DateFormat('d MMM y').format(time)} at ${DateFormat.Hm().format(time)}';
  }

  /// One line for each kind of record there is any of, such as "42 meals".
  static List<String> kinds({
    int meals = 0,
    int waterDays = 0,
    int bodyMetrics = 0,
    int savedFoods = 0,
    bool profile = false,
  }) =>
      [
        if (meals > 0) count(meals, 'meal'),
        if (waterDays > 0) count(waterDays, 'day of water', 'days of water'),
        if (bodyMetrics > 0) count(bodyMetrics, 'body measurement'),
        if (savedFoods > 0) count(savedFoods, 'saved food'),
        if (profile) 'Profile and goals',
      ];

  /// How a restore ended, in a sentence or two.
  static String restoreOutcome(RestoreOutcome outcome) {
    final records = count(outcome.written, 'record');
    return switch (outcome.end) {
      RestoreEnd.completed => 'Restored $records.',
      RestoreEnd.failed =>
        'The restore stopped after ${outcome.written} of ${outcome.total} records. '
            'Run it again to continue; nothing will be added twice.',
      RestoreEnd.cancelled =>
        'The restore stopped because the account signed out. '
            '${outcome.written} of ${outcome.total} records were written.',
      RestoreEnd.notLoaded =>
        'Your records have not finished loading, so nothing was restored. '
            'Try again in a moment.',
    };
  }

  /// The one-time line shown after a sign-in when the account already holds
  /// records, for example "Loaded 42 meals from 3 Nov to 24 Dec from your
  /// account". Null when the account is empty.
  static String? describe(AccountRecords records) {
    if (records.meals.isNotEmpty) {
      final days = [for (final meal in records.meals) meal.dateKey]..sort();
      final range = formatRange(days.first, days.last);
      return [
        'Loaded ${count(records.meals.length, 'meal')}',
        if (range.isNotEmpty) range,
        'from your account',
      ].join(' ');
    }
    final others = records.hydration.length +
        records.bodyMetrics.length +
        records.savedFoods.length;
    return others == 0 ? null : 'Loaded ${count(others, 'record')} from your account';
  }
}
