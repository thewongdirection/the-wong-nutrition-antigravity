import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/health/health_record_mapper.dart';

MealEntry _meal({
  String id = 'uid123_meal_1766550000000000',
  String dateKey = '2026-12-24',
  required String loggedAt,
}) => MealEntry(
  id: id,
  ownerId: 'uid123',
  dateKey: dateKey,
  mealType: MealType.dinner,
  foodName: 'Fish Soup',
  source: FoodSource.sgFoodId,
  servingLabel: '1 bowl',
  servings: 1,
  calories: 320,
  proteinG: 28,
  carbsG: 30,
  fatG: 8,
  loggedAt: loggedAt,
);

void main() {
  group('client record ids', () {
    test('are the same every time and leave the account id out', () {
      final id = HealthRecordMapper.mealRecordId('uid123_meal_1766550000000000');
      expect(id, 'twn_meal_1766550000000000');
      expect(id, isNot(contains('uid123')));
      expect(HealthRecordMapper.mealRecordId('uid123_meal_1766550000000000'), id);
      expect(HealthRecordMapper.hydrationRecordId('2026-12-24'), 'twn_water_2026-12-24');
    });

    test('an id with no account part is still usable', () {
      expect(HealthRecordMapper.mealRecordId('plain'), 'twn_plain');
    });
  });

  group('meal', () {
    test('carries name, meal type, energy and macros at the time it was logged', () {
      final loggedAt = DateTime(2026, 12, 24, 19, 30);
      final record = HealthRecordMapper.meal(
        _meal(loggedAt: loggedAt.toUtc().toIso8601String()),
      )!;
      expect(record.clientRecordId, 'twn_meal_1766550000000000');
      expect(record.clientRecordVersion, 1);
      expect(record.name, 'Fish Soup');
      expect(record.mealType, MealType.dinner);
      expect(record.caloriesKcal, 320);
      expect(record.proteinG, 28);
      expect(record.carbsG, 30);
      expect(record.fatG, 8);
      expect(record.start, loggedAt);
      expect(record.end, loggedAt.add(const Duration(minutes: 1)));
    });

    test('a meal logged for another day is placed at midday of that day', () {
      final record = HealthRecordMapper.meal(
        _meal(
          dateKey: '2026-12-20',
          loggedAt: DateTime(2026, 12, 24, 19, 30).toUtc().toIso8601String(),
        ),
      )!;
      expect(record.start, DateTime(2026, 12, 20, 12));
    });

    test('a meal whose time or date cannot be read is not written', () {
      expect(HealthRecordMapper.meal(_meal(loggedAt: 'sometime')), isNull);
      expect(
        HealthRecordMapper.meal(_meal(dateKey: '2026-13-40', loggedAt: '2026-12-24T10:00:00Z')),
        isNull,
      );
    });
  });

  group('hydration', () {
    test('is the day\'s total in litres, from midnight to the change', () {
      final changedAt = DateTime(2026, 12, 24, 15, 45);
      final record = HealthRecordMapper.hydration(
        dateKey: '2026-12-24',
        waterMl: 1250,
        changedAt: changedAt,
      )!;
      expect(record.clientRecordId, 'twn_water_2026-12-24');
      expect(record.litres, 1.25);
      expect(record.start, DateTime(2026, 12, 24));
      expect(record.end, changedAt);
      expect(record.clientRecordVersion, changedAt.millisecondsSinceEpoch);
    });

    test('a later change has a higher version, so it replaces the earlier total', () {
      HydrationHealthRecord at(int minute) => HealthRecordMapper.hydration(
        dateKey: '2026-12-24',
        waterMl: 500,
        changedAt: DateTime(2026, 12, 24, 10, minute),
      )!;
      expect(at(5).clientRecordVersion, greaterThan(at(4).clientRecordVersion));
      expect(at(5).clientRecordId, at(4).clientRecordId);
    });

    test('the record always ends after it starts', () {
      final atMidnight = HealthRecordMapper.hydration(
        dateKey: '2026-12-24',
        waterMl: 250,
        changedAt: DateTime(2026, 12, 24),
      )!;
      expect(atMidnight.end.isAfter(atMidnight.start), isTrue);
    });

    test('a past day is recorded within that day', () {
      final record = HealthRecordMapper.hydration(
        dateKey: '2026-12-20',
        waterMl: 250,
        changedAt: DateTime(2026, 12, 24, 9),
      )!;
      expect(record.start, DateTime(2026, 12, 20));
      expect(record.end, DateTime(2026, 12, 20, 23, 59));
    });

    test('a bad date is not written', () {
      expect(
        HealthRecordMapper.hydration(dateKey: 'today', waterMl: 250, changedAt: DateTime(2026)),
        isNull,
      );
    });
  });
}
