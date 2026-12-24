// Dates and time zones across A to D. Every test here holds in any time
// zone; the suite is also run with TZ=Asia/Singapore (UTC+8) and
// TZ=Pacific/Honolulu (UTC-10), where the last two groups check the exact
// calendar days. The instants are given in UTC, just before and just after
// local midnight in those two zones, at month and year ends and on 29 Feb.
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/account_notice.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/health/burned_calories_service.dart';
import 'package:the_wong_nutrition/services/health/health_record_mapper.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';

import 'support.dart';

/// UTC instants one millisecond before, at, and one second after local
/// midnight in UTC+8 (16:00Z) and UTC-10 (10:00Z).
List<DateTime> _instants() {
  final days = [
    DateTime.utc(2026, 12, 24), // an ordinary day
    DateTime.utc(2026, 11, 30), // month end
    DateTime.utc(2026, 12, 31), // year end
    DateTime.utc(2027, 1, 1),
    DateTime.utc(2028, 2, 28), // into 29 Feb
    DateTime.utc(2028, 2, 29), // out of 29 Feb
    DateTime.utc(2028, 3, 1),
    DateTime.utc(2027, 2, 28), // no 29 Feb this year
  ];
  return [
    for (final day in days)
      for (final hour in [10, 16])
        for (final shift in const [
          Duration(milliseconds: -1),
          Duration.zero,
          Duration(seconds: 1),
        ])
          day.add(Duration(hours: hour)).add(shift),
  ];
}

String _localKey(DateTime instant) => InputSanitizer.formatDateKey(instant.toLocal());

DateTime _localMidnight(String dateKey) {
  final parts = dateKey.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}

MealEntry _mealAt(DateTime instant, {String? dateKey}) => sampleMeal(
      'tz${instant.microsecondsSinceEpoch}',
      dateKey: dateKey ?? _localKey(instant),
      loggedAt: instant.toIso8601String(),
    );

final int _offsetHours = DateTime(2026, 12, 25, 12).timeZoneOffset.inHours;

void main() {
  group('meals written to Health Connect', () {
    test('a meal logged now is written at the moment it was logged, on its own day', () {
      for (final instant in _instants()) {
        final record = HealthRecordMapper.meal(_mealAt(instant))!;
        expect(record.start.isAtSameMomentAs(instant), isTrue, reason: '$instant');
        expect(_localKey(record.start), _localKey(instant), reason: '$instant');
        expect(record.end.isAfter(record.start), isTrue, reason: '$instant');
        expect(record.end.difference(record.start), lessThanOrEqualTo(const Duration(minutes: 1)));
      }
    });

    test('a meal logged for another day is written inside that day, not today', () {
      for (final instant in _instants()) {
        for (final days in [-1, 1, -40, 366]) {
          final local = instant.toLocal();
          final other = InputSanitizer.formatDateKey(
            DateTime(local.year, local.month, local.day + days),
          );
          final record = HealthRecordMapper.meal(_mealAt(instant, dateKey: other))!;
          expect(_localKey(record.start), other, reason: '$instant for $other');
          expect(_localKey(record.end), other, reason: '$instant for $other');
        }
      }
    });

    test('a logged time written without a zone is read as UTC, not as local time', () {
      final meal = sampleMeal('nz', dateKey: '2026-12-24', loggedAt: '2026-12-24T03:00:00.000');
      final record = HealthRecordMapper.meal(meal)!;
      // 03:00 UTC is still 24 Dec in UTC+8, and is 23 Dec in UTC-10, where
      // the meal is then placed at midday of the day it was logged for.
      if (_localKey(DateTime.utc(2026, 12, 24, 3)) == '2026-12-24') {
        expect(record.start.isAtSameMomentAs(DateTime.utc(2026, 12, 24, 3)), isTrue);
      } else {
        expect(record.start, DateTime(2026, 12, 24, 12));
      }
      expect(_localKey(record.start), '2026-12-24');
    });

    test('a date that does not exist gives no record rather than a wrong day', () {
      for (final bad in ['2027-02-29', '2026-02-30', '2026-13-01', 'yesterday', '']) {
        expect(
          HealthRecordMapper.hydration(
            dateKey: bad,
            waterMl: 500,
            changedAt: DateTime.utc(2026, 12, 24, 4),
          ),
          isNull,
          reason: bad,
        );
      }
      expect(
        HealthRecordMapper.hydration(
          dateKey: '2028-02-29',
          waterMl: 500,
          changedAt: DateTime.utc(2028, 2, 29, 4),
        ),
        isNotNull,
      );
    });
  });

  group('water written to Health Connect', () {
    test('the day\'s record starts at local midnight and stays inside the day', () {
      for (final instant in _instants()) {
        for (final days in [0, -1, -31]) {
          final local = instant.toLocal();
          final day = DateTime(local.year, local.month, local.day + days);
          final key = InputSanitizer.formatDateKey(day);
          final record = HealthRecordMapper.hydration(
            dateKey: key,
            waterMl: 750,
            changedAt: instant,
          )!;
          final nextMidnight = DateTime(day.year, day.month, day.day + 1);
          expect(record.start, _localMidnight(key), reason: '$instant for $key');
          expect(record.end.isAfter(record.start), isTrue, reason: '$instant for $key');
          expect(record.end.isAfter(nextMidnight), isFalse, reason: '$instant for $key');
          expect(record.litres, 0.75);
          expect(record.clientRecordId, 'twn_water_$key');
        }
      }
    });

    test('a later change always has a higher version, whatever the zone', () {
      final instants = _instants()..sort();
      for (var i = 1; i < instants.length; i++) {
        final earlier = HealthRecordMapper.hydration(
          dateKey: '2026-12-24',
          waterMl: 250,
          changedAt: instants[i - 1],
        )!;
        final later = HealthRecordMapper.hydration(
          dateKey: '2026-12-24',
          waterMl: 500,
          changedAt: instants[i].toLocal(),
        )!;
        expect(later.clientRecordVersion, greaterThan(earlier.clientRecordVersion));
      }
    });
  });

  group('backup', () {
    test('the dated copy is named for the local day; the time inside is UTC', () async {
      for (final instant in _instants()) {
        final device = Device(
          source: FakeSource(meals: [_mealAt(instant)]),
          now: instant.toLocal(),
        );
        await device.backup.setEnabled(true);
        expect(await device.backup.backUpNow(), isTrue);
        final name = 'nutrition-backup-${_localKey(instant)}.json';
        expect(device.drive.names, contains(name), reason: '$instant');
        final created = device.latest().createdAtUtc;
        expect(created.endsWith('Z'), isTrue, reason: created);
        expect(DateTime.parse(created).isAtSameMomentAs(instant), isTrue, reason: created);
        expect(device.latest().meals.single.dateKey, _localKey(instant));
      }
    });

    test('one second either side of local midnight makes two days\' copies', () async {
      final now = DateTime(2026, 12, 31, 23, 59, 59);
      final device = Device(source: FakeSource(meals: [sampleMeal('1')]), now: now);
      await device.backup.setEnabled(true);
      await device.backup.backUpNow();
      device.advance(const Duration(seconds: 2));
      await device.backup.backUpNow();
      expect(
        device.drive.names.where((n) => n != latestFile),
        ['nutrition-backup-2026-12-31.json', 'nutrition-backup-2027-01-01.json'],
      );
    });

    test('a deletion is stamped in UTC', () async {
      for (final instant in _instants().take(6)) {
        final device = Device(
          source: FakeSource(meals: [sampleMeal('1')]),
          now: instant.toLocal(),
        );
        await device.deleteMeal('owner1_meal_1');
        final pending = await device.settings.pendingTombstones(sampleOwner);
        expect(pending.single.deletedAtUtc.endsWith('Z'), isTrue);
        expect(DateTime.parse(pending.single.deletedAtUtc).isAtSameMomentAs(instant), isTrue);
      }
    });

    test('times are compared as instants: zone-less means UTC, offsets are honoured', () {
      expect(BackupTime.parse('2026-12-24T16:00:00'), DateTime.utc(2026, 12, 24, 16));
      expect(BackupTime.parse('2026-12-24T16:00:00Z'), DateTime.utc(2026, 12, 24, 16));
      expect(BackupTime.parse('2026-12-25T00:00:00+08:00'), DateTime.utc(2026, 12, 24, 16));
      expect(BackupTime.parse('2026-12-24T06:00:00-10:00'), DateTime.utc(2026, 12, 24, 16));
      expect(BackupTime.isLater('2026-12-25T00:00:01+08:00', '2026-12-24T06:00:00-10:00'), isTrue);
      expect(BackupTime.isLater('2026-12-25T00:00:00+08:00', '2026-12-24T06:00:00-10:00'), isFalse);
      expect(BackupTime.isLater('2026-12-24T23:59:59-10:00', '2026-12-25T12:00:00+08:00'), isTrue);
      expect(BackupTime.isLater('not a time', '2026-12-25T12:00:00Z'), isFalse);
      expect(BackupTime.isLater('2026-12-25T12:00:00Z', ''), isFalse);
      expect(BackupTime.isLater(null, null), isFalse);
    });

    test('the words for a day never slip to the day before or after', () {
      expect(AccountNotice.formatDay('2026-12-31'), '31 Dec');
      expect(AccountNotice.formatDay('2027-01-01'), '1 Jan');
      expect(AccountNotice.formatDay('2028-02-29'), '29 Feb');
      expect(AccountNotice.formatDay('2026-03-01', withYear: true), '1 Mar 2026');
      expect(AccountNotice.formatRange('2026-12-31', '2027-01-01'), 'from 31 Dec 2026 to 1 Jan 2027');
      expect(AccountNotice.formatRange('2028-02-28', '2028-03-01'), 'from 28 Feb to 1 Mar');
    });
  });

  group('burned calories', () {
    test('the range read is the local day: local midnight up to now', () async {
      for (final instant in _instants()) {
        final now = instant.toLocal();
        final reader = ScriptedEnergyReader();
        final service = BurnedCaloriesService(
          reader: reader,
          settings: DeviceSettings(MemorySettingsStore()),
          clock: () => now,
        );
        addTearDown(service.dispose);
        await service.refresh(ownerId: 'owner1', day: now);
        final key = _localKey(instant);
        if (now == _localMidnight(key)) {
          // The day has only just begun: nothing to read yet.
          expect(reader.reads, isEmpty, reason: '$instant');
          expect(service.kcalFor(key), 0, reason: '$instant');
          continue;
        }
        final range = reader.reads.single;
        expect(range.start.isUtc, isFalse);
        expect(range.start, _localMidnight(key), reason: '$instant');
        expect(range.end.isAtSameMomentAs(instant), isTrue, reason: '$instant');
        expect(service.kcalFor(key), 320, reason: '$instant');

        // Yesterday, read at the same moment, is a whole day ending where
        // today begins.
        final yesterday = DateTime(now.year, now.month, now.day - 1);
        await service.refresh(ownerId: 'owner1', day: yesterday);
        final whole = reader.reads.last;
        expect(whole.start, yesterday, reason: '$instant');
        expect(whole.end, _localMidnight(key), reason: '$instant');
        expect(service.kcalFor(InputSanitizer.formatDateKey(yesterday)), 320);
      }
    });
  });

  group('in Singapore (UTC+8)', () {
    final skip = _offsetHours == 8 ? null : 'runs with TZ=Asia/Singapore';

    test('local midnight is 16:00 UTC', () {
      const days = {
        '2026-12-24T15:59:59.999Z': '2026-12-24',
        '2026-12-24T16:00:00.000Z': '2026-12-25',
        '2026-11-30T15:59:59.999Z': '2026-11-30',
        '2026-11-30T16:00:00.000Z': '2026-12-01',
        '2026-12-31T15:59:59.999Z': '2026-12-31',
        '2026-12-31T16:00:00.000Z': '2027-01-01',
        '2028-02-28T16:00:00.000Z': '2028-02-29',
        '2028-02-29T15:59:59.999Z': '2028-02-29',
        '2028-02-29T16:00:00.000Z': '2028-03-01',
        '2027-02-28T16:00:00.000Z': '2027-03-01',
      };
      days.forEach((utc, day) {
        final instant = DateTime.parse(utc);
        final record = HealthRecordMapper.meal(_mealAt(instant, dateKey: day))!;
        expect(record.start.isAtSameMomentAs(instant), isTrue, reason: utc);
        expect(_localKey(record.start), day, reason: utc);
        final water = HealthRecordMapper.hydration(dateKey: day, waterMl: 250, changedAt: instant)!;
        expect(water.start.toUtc(), DateTime.parse('${day}T00:00:00+08:00').toUtc(), reason: utc);
      });
    }, skip: skip);

    test('a backup just after midnight on 1 Jan is the 2027-01-01 copy', () async {
      final device = Device(
        source: FakeSource(meals: [sampleMeal('1')]),
        now: DateTime.utc(2026, 12, 31, 16, 0, 1).toLocal(),
      );
      await device.backup.setEnabled(true);
      await device.backup.backUpNow();
      expect(device.drive.names, contains('nutrition-backup-2027-01-01.json'));
      expect(device.latest().createdAtUtc, '2026-12-31T16:00:01.000Z');
    }, skip: skip);
  });

  group('in Honolulu (UTC-10)', () {
    final skip = _offsetHours == -10 ? null : 'runs with TZ=Pacific/Honolulu';

    test('local midnight is 10:00 UTC', () {
      const days = {
        '2026-12-25T09:59:59.999Z': '2026-12-24',
        '2026-12-25T10:00:00.000Z': '2026-12-25',
        '2026-12-01T09:59:59.999Z': '2026-11-30',
        '2026-12-01T10:00:00.000Z': '2026-12-01',
        '2027-01-01T09:59:59.999Z': '2026-12-31',
        '2027-01-01T10:00:00.000Z': '2027-01-01',
        '2028-02-29T10:00:00.000Z': '2028-02-29',
        '2028-03-01T09:59:59.999Z': '2028-02-29',
        '2028-03-01T10:00:00.000Z': '2028-03-01',
        '2027-03-01T09:59:59.999Z': '2027-02-28',
      };
      days.forEach((utc, day) {
        final instant = DateTime.parse(utc);
        final record = HealthRecordMapper.meal(_mealAt(instant, dateKey: day))!;
        expect(record.start.isAtSameMomentAs(instant), isTrue, reason: utc);
        expect(_localKey(record.start), day, reason: utc);
        final water = HealthRecordMapper.hydration(dateKey: day, waterMl: 250, changedAt: instant)!;
        expect(water.start.toUtc(), DateTime.parse('${day}T00:00:00-10:00').toUtc(), reason: utc);
      });
    }, skip: skip);

    test('a backup at 09:59 UTC on 1 Jan is still the 2026-12-31 copy', () async {
      final device = Device(
        source: FakeSource(meals: [sampleMeal('1')]),
        now: DateTime.utc(2027, 1, 1, 9, 59, 59).toLocal(),
      );
      await device.backup.setEnabled(true);
      await device.backup.backUpNow();
      expect(device.drive.names, contains('nutrition-backup-2026-12-31.json'));
      expect(device.latest().createdAtUtc, '2027-01-01T09:59:59.000Z');
    }, skip: skip);
  });
}
