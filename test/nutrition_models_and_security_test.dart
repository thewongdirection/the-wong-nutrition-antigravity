import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';

void main() {
  group('InputSanitizer cybersecurity & validation', () {
    test('strips control characters and enforces maxLength', () {
      final raw = '  Chicken\x00Rice\x07\x1F  ';
      expect(InputSanitizer.cleanText(raw), 'ChickenRice');
      expect(
        InputSanitizer.cleanText('A' * 500, maxLength: 160).length,
        160,
      );
    });

    test('rejects malicious barcodes (path traversal, injection, oversized)', () {
      expect(InputSanitizer.sanitizeBarcode('../../etc/passwd'), '');
      expect(InputSanitizer.sanitizeBarcode('8888;DROP TABLE'), '');
      expect(InputSanitizer.sanitizeBarcode('123'), '');
      expect(InputSanitizer.sanitizeBarcode('1' * 65), '');
      expect(InputSanitizer.sanitizeBarcode(' 8888021200018 '), '8888021200018');
    });

    test('blocks unsafe photoDataUrl payloads (XSS, SVG, HTML, oversized)', () {
      expect(InputSanitizer.sanitizePhotoDataUrl('javascript:alert(1)'), '');
      expect(
        InputSanitizer.sanitizePhotoDataUrl('data:image/svg+xml;base64,PHN2Zz4='),
        '',
      );
      expect(
        InputSanitizer.sanitizePhotoDataUrl('data:text/html;base64,PHNjcmlwdD4='),
        '',
      );
      final huge = 'data:image/jpeg;base64,${'A' * 120000}';
      expect(InputSanitizer.sanitizePhotoDataUrl(huge), '');

      const valid = 'data:image/jpeg;base64,/9j/4AAQSkZJRg==';
      expect(InputSanitizer.sanitizePhotoDataUrl(valid), valid);
    });

    test('validates dateKey calendar validity and falls back safely on malformed input', () {
      expect(InputSanitizer.sanitizeDateKey('2026-12-22'), '2026-12-22');
      final fallback = DateTime(2026, 12, 22);
      expect(
        InputSanitizer.sanitizeDateKey('2026/12/22;rm -rf', fallbackDate: fallback),
        '2026-12-22',
      );
      expect(
        InputSanitizer.sanitizeDateKey('2026-02-31', fallbackDate: fallback),
        '2026-12-22',
      );
      expect(
        InputSanitizer.sanitizeDateKey('2026-99-99', fallbackDate: fallback),
        '2026-12-22',
      );
    });

    test('clamps NaN, Infinity, and out-of-range numbers', () {
      expect(InputSanitizer.clampDouble(double.nan, 0, 100, fallback: 5), 5);
      expect(InputSanitizer.clampDouble(double.infinity, 0, 100, fallback: 5), 5);
      expect(InputSanitizer.clampDouble(-999, 0, 100), 0);
      expect(InputSanitizer.clampDouble(999999, 0, 100), 100);
    });
  });

  group('Model serialization bounds matching firestore.rules', () {
    test('UserProfile clamps extreme targets safely', () {
      final profile = UserProfile.fromMap({
        'ownerId': 'uid_123',
        'fitnessGoalMode': 'invalid_mode',
        'dailyCalorieGoal': 999999,
        'dailyProteinGoal': -50,
        'weeklyCalorieGoal': 100,
        'warningThresholdPct': 10,
        'reminderHour': 99,
      });
      expect(profile.fitnessGoalMode, FitnessGoalMode.maintain);
      expect(profile.dailyCalorieGoal, 10000);
      expect(profile.dailyProteinGoal, 20);
      expect(profile.weeklyCalorieGoal, 5600);
      expect(profile.warningThresholdPct, 70);
      expect(profile.reminderHour, 23);
    });

    test('MealEntry round-trip preserves valid nutrition and strips bad photo URL', () {
      final entry = MealEntry(
        id: 'm1',
        ownerId: 'uid_abc',
        dateKey: '2026-12-22',
        mealType: MealType.lunch,
        foodName: 'Hainanese Chicken Rice',
        source: FoodSource.sgFoodId,
        servingLabel: '1 plate',
        servings: 1.5,
        calories: 787.5,
        proteinG: 33,
        carbsG: 96.75,
        fatG: 29.7,
        photoDataUrl: 'data:text/html;base64,abc',
        loggedAt: '2026-12-22T05:00:00Z',
      );
      final map = entry.toMap();
      expect(map['photoDataUrl'], '');
      expect(map['ownerId'], 'uid_abc');
      final decoded = MealEntry.fromMap('m1', map);
      expect(decoded.calories, 787.5);
      expect(decoded.mealType, MealType.lunch);
    });

    test('MacroTotals accurately sums entries', () {
      final totals = MacroTotals.fromEntries([
        const MealEntry(
          id: '1',
          ownerId: 'u',
          dateKey: '2026-12-22',
          mealType: MealType.breakfast,
          foodName: 'Eggs',
          source: FoodSource.sgFoodId,
          servingLabel: '2 eggs',
          servings: 1,
          calories: 156,
          proteinG: 13.2,
          carbsG: 1.2,
          fatG: 10.6,
          loggedAt: '2026-12-22T01:00:00Z',
        ),
        const MealEntry(
          id: '2',
          ownerId: 'u',
          dateKey: '2026-12-22',
          mealType: MealType.lunch,
          foodName: 'Chicken Rice',
          source: FoodSource.sgFoodId,
          servingLabel: '1 plate',
          servings: 1,
          calories: 525,
          proteinG: 22,
          carbsG: 64.5,
          fatG: 19.8,
          loggedAt: '2026-12-22T05:00:00Z',
        ),
      ]);
      expect(totals.calories, closeTo(681, 0.01));
      expect(totals.proteinG, closeTo(35.2, 0.01));
      expect(totals.carbsG, closeTo(65.7, 0.01));
      expect(totals.fatG, closeTo(30.4, 0.01));
    });
  });
}
