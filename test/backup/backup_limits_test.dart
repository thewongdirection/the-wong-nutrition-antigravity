// The app never writes a backup it would refuse to read, and never
// believes a record stamped later than its backup. Sample data only.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';

import 'support.dart';

String _photo(int chars) {
  const head = 'data:image/jpeg;base64,';
  return '$head${'A' * (chars - head.length)}';
}

/// A meal whose text fields are as long as they may be.
MealEntry _longMeal(int i, {String photoDataUrl = ''}) => MealEntry(
      id: 'owner1_meal_${1700000000000000 + i}',
      ownerId: sampleOwner,
      dateKey: '2026-01-01',
      mealType: MealType.dinner,
      foodName: 'N' * 160,
      brand: 'B' * 120,
      source: FoodSource.photo,
      servingLabel: 'S' * 80,
      servings: 1,
      calories: 500,
      proteinG: 25,
      carbsG: 60,
      fatG: 15,
      photoDataUrl: photoDataUrl,
      loggedAt: DateTime.utc(2026, 1, 1).add(Duration(seconds: i)).toIso8601String(),
    );

/// How many bytes one such meal adds to a backup file.
int _bytesPerLongMeal() {
  int size(int meals) => utf8
      .encode(BackupCodec.encode(sampleSnapshot(meals: [for (var i = 0; i < meals; i++) _longMeal(i)])))
      .length;
  return (size(101) - size(1)) ~/ 100;
}

void main() {
  group('BackupCodec.tryEncode', () {
    test('an ordinary account is written and read back', () {
      final text = BackupCodec.tryEncode(sampleSnapshot(meals: [sampleMeal('1')]));
      expect(BackupCodec.decode(text!).snapshot!.meals.single.id, 'owner1_meal_1');
      expect(BackupCodec.encode(sampleSnapshot(meals: [sampleMeal('1')])), text);
    });

    test('exactly as many records as a list may hold are written; one more is not', () {
      final water = [
        for (var i = 0; i < BackupCodec.maxRecordsPerList + 1; i++)
          sampleWater(
            DateTime.utc(1800, 1, 1 + i).toIso8601String().substring(0, 10),
            250,
          ),
      ];
      final full = sampleSnapshot(hydration: water.sublist(1));
      expect(BackupCodec.decode(BackupCodec.tryEncode(full)!).ok, isTrue);
      final over = sampleSnapshot(hydration: water);
      expect(BackupCodec.tryEncode(over), isNull);
      expect(() => BackupCodec.encode(over), throwsStateError);
    });

    test('more deletions than a backup may list are not written', () {
      final deleted = [
        for (var i = 0; i <= BackupSnapshot.maxTombstones; i++)
          BackupTombstone(
            collection: BackupCollection.meals,
            id: 'owner1_meal_$i',
            deletedAtUtc: '2026-12-20T00:00:00.000Z',
          ),
      ];
      expect(BackupCodec.tryEncode(sampleSnapshot(deleted: deleted)), isNull);
      expect(BackupCodec.tryEncode(sampleSnapshot(deleted: deleted.sublist(1))), isNotNull);
    });

    test('photos give way, oldest first, when the records leave little room', () {
      // Enough long-named meals to leave about 2.5 MiB for 4 MiB of photos.
      final count = (BackupCodec.maxBytes - 2621440) ~/ _bytesPerLongMeal();
      final meals = [
        for (var i = 0; i < count; i++)
          _longMeal(i, photoDataUrl: i >= count - 40 ? _photo(100000) : ''),
      ];
      final text = BackupCodec.tryEncode(sampleSnapshot(meals: meals))!;
      final bytes = utf8.encode(text).length;
      expect(bytes, lessThanOrEqualTo(BackupCodec.maxBytes));
      final read = BackupCodec.decode(text).snapshot!;
      expect(read.meals, hasLength(count), reason: 'no record is dropped');
      final withPhoto = read.meals.where((m) => m.photoDataUrl.isNotEmpty).toList();
      expect(withPhoto.length, inInclusiveRange(20, 30));
      expect(BackupCodec.maxBytes - bytes, lessThan(100000), reason: 'the room is used');
      final oldestKept =
          withPhoto.map((m) => m.loggedAt).reduce((a, b) => a.compareTo(b) < 0 ? a : b);
      for (final meal in read.meals.where((m) => m.photoDataUrl.isEmpty)) {
        expect(meal.loggedAt.compareTo(oldestKept), lessThan(0));
      }
    });

    test('records too large for one file, even without photos, are not written', () {
      final count = BackupCodec.maxBytes ~/ _bytesPerLongMeal() + 200;
      final meals = [
        for (var i = 0; i < count; i++) _longMeal(i, photoDataUrl: i == 0 ? _photo(1000) : ''),
      ];
      expect(count, lessThan(BackupCodec.maxRecordsPerList));
      expect(BackupCodec.tryEncode(sampleSnapshot(meals: meals)), isNull);
    });
  });

  group('BackupTime.isLater with the time the backup was written', () {
    const written = '2026-12-24T06:00:00.000Z';

    test('a later record from before the backup is believed', () {
      expect(
        BackupTime.isLater('2026-12-24T05:00:00.000Z', '2026-12-23T00:00:00.000Z', writtenAt: written),
        isTrue,
      );
    });

    test('a record stamped within the allowance after the backup is believed', () {
      final edge = BackupTime.parse(written)!.add(BackupTime.clockSkewAllowance);
      expect(
        BackupTime.isLater(edge.toIso8601String(), '2026-12-23T00:00:00.000Z', writtenAt: written),
        isTrue,
      );
      expect(
        BackupTime.isLater(
          edge.add(const Duration(milliseconds: 1)).toIso8601String(),
          '2026-12-23T00:00:00.000Z',
          writtenAt: written,
        ),
        isFalse,
      );
    });

    test('a record from the far future is not believed', () {
      expect(
        BackupTime.isLater('2099-01-01T00:00:00.000Z', '2026-12-23T00:00:00.000Z', writtenAt: written),
        isFalse,
      );
      // Without the backup's time the plain comparison is unchanged.
      expect(BackupTime.isLater('2099-01-01T00:00:00.000Z', '2026-12-23T00:00:00.000Z'), isTrue);
    });

    test('an unreadable backup time believes nothing', () {
      expect(
        BackupTime.isLater('2026-12-24T05:00:00.000Z', '2026-12-23T00:00:00.000Z', writtenAt: 'soon'),
        isFalse,
      );
    });
  });
}
