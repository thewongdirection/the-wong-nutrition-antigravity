import 'package:intl/intl.dart';

import 'backup_data_source.dart';

/// Plain-language wording for records and dates, shared by the sign-in
/// notice and the restore sheet.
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
