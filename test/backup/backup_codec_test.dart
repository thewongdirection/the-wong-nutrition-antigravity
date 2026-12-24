import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/canonical_json.dart';
import 'package:the_wong_nutrition/services/backup/crc32.dart';

import 'support.dart';

BackupSnapshot _full() => sampleSnapshot(
  profile: sampleProfile(),
  meals: [sampleMeal('1'), sampleMeal('2', loggedAt: '2026-12-21T04:00:00.000Z')],
  hydration: [sampleWater('2026-12-20', 1250)],
  bodyMetrics: [sampleMetric('1')],
  savedFoods: [sampleFood('1')],
  deleted: const [
    BackupTombstone(
      collection: BackupCollection.meals,
      id: 'owner1_meal_gone',
      deletedAtUtc: '2026-12-22T00:00:00.000Z',
    ),
  ],
);

BackupDecodeFailure? _refusal(String text) => BackupCodec.decode(text).failure;

void main() {
  group('Crc32', () {
    test('matches the standard check value', () {
      expect(Crc32.hexOf(utf8.encode('123456789')), 'cbf43926');
      expect(Crc32.hexOf(const []), '00000000');
    });
  });

  group('CanonicalJson', () {
    test('sorts keys and writes whole numbers without a fraction', () {
      expect(
        CanonicalJson.encode({'b': 5.0, 'a': [1, 2.5, true, null, 'x"y']}),
        '{"a":[1,2.5,true,null,"x\\"y"],"b":5}',
      );
    });

    test('gives the same text whatever order the keys were added in', () {
      expect(CanonicalJson.encode({'x': 1, 'y': 2}), CanonicalJson.encode({'y': 2, 'x': 1}));
    });
  });

  group('BackupCodec round trip', () {
    test('every kind of record survives encode then decode', () {
      final decoded = BackupCodec.decode(BackupCodec.encode(_full()));
      expect(decoded.ok, isTrue);
      final snapshot = decoded.snapshot!;
      expect(snapshot.createdAtUtc, '2026-12-24T06:00:00.000Z');
      expect(snapshot.profile!.dailyCalorieGoal, sampleProfile().dailyCalorieGoal);
      expect(snapshot.meals.map((m) => m.id), unorderedEquals(['owner1_meal_1', 'owner1_meal_2']));
      expect(snapshot.meals.first.foodName, 'Chicken Rice');
      expect(snapshot.hydration.single.waterMl, 1250);
      expect(snapshot.bodyMetrics.single.weightKg, 70);
      expect(snapshot.savedFoods.single.name, 'Oat Bar 1');
      expect(snapshot.deleted.single.id, 'owner1_meal_gone');
      expect(snapshot.checksum, hasLength(8));
    });

    test('the file has the documented keys, counts and app id', () {
      final file = decodedFile(_full());
      expect(file.keys, containsAll(['schemaVersion', 'createdAtUtc', 'app', 'counts', 'checksum']));
      expect(file['schemaVersion'], 1);
      expect(file['app'], 'the-wong-nutrition');
      expect(file['counts'], {
        'meals': 2,
        'hydration': 1,
        'bodyMetrics': 1,
        'savedFoods': 1,
        'deleted': 1,
      });
    });

    test('an empty account and a missing profile round trip', () {
      final decoded = BackupCodec.decode(BackupCodec.encode(sampleSnapshot()));
      expect(decoded.ok, isTrue);
      expect(decoded.snapshot!.profile, isNull);
      expect(decoded.snapshot!.meals, isEmpty);
    });

    test('a meal keeps its small synced thumbnail', () {
      const photo = 'data:image/jpeg;base64,AAAA';
      final decoded = BackupCodec.decode(
        BackupCodec.encode(sampleSnapshot(meals: [sampleMeal('1', photoDataUrl: photo)])),
      );
      expect(decoded.snapshot!.meals.single.photoDataUrl, photo);
    });

    test('decodeBytes reads what encode wrote', () {
      final bytes = utf8.encode(BackupCodec.encode(_full()));
      expect(BackupCodec.decodeBytes(bytes).ok, isTrue);
    });
  });

  group('BackupCodec refuses the whole file', () {
    test('when it is not JSON, is empty or is cut short', () {
      final good = BackupCodec.encode(_full());
      expect(_refusal('not json'), BackupDecodeFailure.notJson);
      expect(_refusal(''), BackupDecodeFailure.notJson);
      expect(_refusal(good.substring(0, good.length ~/ 2)), BackupDecodeFailure.notJson);
      expect(
        BackupCodec.decodeBytes(const [0xFF, 0xFE, 0x00]).failure,
        BackupDecodeFailure.notJson,
      );
    });

    test('when it is JSON of the wrong kind', () {
      expect(_refusal('[]'), BackupDecodeFailure.wrongShape);
      expect(_refusal('{}'), BackupDecodeFailure.wrongShape);
      expect(_refusal('"text"'), BackupDecodeFailure.wrongShape);
    });

    test('when the schema version is not this one', () {
      final file = decodedFile(_full())..['schemaVersion'] = 2;
      expect(_refusal(resigned(file)), BackupDecodeFailure.wrongSchemaVersion);
    });

    test('when the contents do not match the checksum', () {
      final file = decodedFile(_full());
      (file['meals'] as List).first['calories'] = 9999;
      expect(_refusal(jsonEncode(file)), BackupDecodeFailure.badChecksum);
    });

    test('when the counts do not match the records', () {
      final file = decodedFile(_full());
      (file['counts'] as Map)['meals'] = 3;
      expect(_refusal(resigned(file)), BackupDecodeFailure.countsMismatch);
    });

    test('when a field has the wrong type, is missing or is extra', () {
      final wrongType = decodedFile(_full());
      (wrongType['meals'] as List).first['calories'] = 'many';
      expect(_refusal(resigned(wrongType)), BackupDecodeFailure.wrongShape);

      final missing = decodedFile(_full());
      ((missing['meals'] as List).first as Map).remove('loggedAt');
      expect(_refusal(resigned(missing)), BackupDecodeFailure.wrongShape);

      final extra = decodedFile(_full());
      (extra['bodyMetrics'] as List).first['note'] = 'x';
      expect(_refusal(resigned(extra)), BackupDecodeFailure.wrongShape);

      final extraTop = decodedFile(_full())..['token'] = 'x';
      expect(_refusal(resigned(extraTop)), BackupDecodeFailure.wrongShape);

      final listAsMap = decodedFile(_full())..['meals'] = <String, dynamic>{};
      expect(_refusal(resigned(listAsMap)), BackupDecodeFailure.wrongShape);
    });

    test('when it is another app\'s file', () {
      final file = decodedFile(_full())..['app'] = 'something-else';
      expect(_refusal(resigned(file)), BackupDecodeFailure.wrongShape);
    });

    test('when a date or time is impossible, rather than swapping in today', () {
      final badDate = decodedFile(_full());
      (badDate['meals'] as List).first['dateKey'] = '2026-02-31';
      expect(_refusal(resigned(badDate)), BackupDecodeFailure.wrongShape);

      final badTime = decodedFile(_full());
      (badTime['bodyMetrics'] as List).first['recordedAt'] = 'yesterday';
      expect(_refusal(resigned(badTime)), BackupDecodeFailure.wrongShape);
    });

    test('when two records share an id', () {
      final file = decodedFile(_full());
      final meals = file['meals'] as List;
      (meals[1] as Map)['id'] = (meals[0] as Map)['id'];
      expect(_refusal(resigned(file)), BackupDecodeFailure.wrongShape);
    });

    test('when a deleted entry is malformed', () {
      final file = decodedFile(_full());
      (file['deleted'] as List).first['collection'] = 'users';
      expect(_refusal(resigned(file)), BackupDecodeFailure.wrongShape);
    });

    test('when it is larger than the cap', () {
      final big = List<int>.filled(BackupCodec.maxBytes + 1, 0x20);
      expect(BackupCodec.decodeBytes(big).failure, BackupDecodeFailure.tooLarge);
    });
  });

  group('BackupCodec sanitises on the way in', () {
    test('numbers outside the documented bounds are clamped', () {
      final file = decodedFile(_full());
      (file['meals'] as List).first['calories'] = 999999;
      final decoded = BackupCodec.decode(resigned(file));
      expect(decoded.ok, isTrue);
      expect(decoded.snapshot!.meals.map((m) => m.calories), contains(15000));
    });

    test('a photo that is not a plain image data URL is dropped', () {
      final file = decodedFile(_full());
      (file['meals'] as List).first['photoDataUrl'] = 'javascript:alert(1)';
      final decoded = BackupCodec.decode(resigned(file));
      expect(decoded.snapshot!.meals.every((m) => m.photoDataUrl.isEmpty), isTrue);
    });

    test('control characters are stripped from names', () {
      final file = decodedFile(_full());
      (file['savedFoods'] as List).first['name'] = 'Oat\u0007 Bar';
      final decoded = BackupCodec.decode(resigned(file));
      expect(decoded.snapshot!.savedFoods.single.name, 'Oat Bar');
    });
  });

  group('tombstones', () {
    BackupTombstone t(String id, String at) => BackupTombstone(
      collection: BackupCollection.meals,
      id: id,
      deletedAtUtc: at,
    );

    test('merge keeps one entry per record, oldest first', () {
      final merged = BackupSnapshot.mergeTombstones(
        [t('a', '2026-12-01T00:00:00Z'), t('b', '2026-12-03T00:00:00Z')],
        [t('a', '2026-12-02T00:00:00Z'), t('c', '2026-12-01T12:00:00Z')],
      );
      expect(merged.map((e) => e.id), ['c', 'a', 'b']);
      expect(merged[1].deletedAtUtc, '2026-12-02T00:00:00Z');
    });

    test('merge keeps only the newest 2000', () {
      final many = [
        for (var i = 0; i < 2100; i++)
          t('m$i', DateTime.utc(2026, 1, 1).add(Duration(minutes: i)).toIso8601String()),
      ];
      final merged = BackupSnapshot.mergeTombstones(many, const []);
      expect(merged, hasLength(BackupSnapshot.maxTombstones));
      expect(merged.first.id, 'm100');
      expect(merged.last.id, 'm2099');
    });
  });

  group('BackupTime', () {
    test('a time without a zone is read as UTC', () {
      expect(BackupTime.parse('2026-12-20T04:00:00'), DateTime.utc(2026, 12, 20, 4));
    });

    test('times in different zones compare as instants', () {
      expect(BackupTime.isLater('2026-12-20T12:00:00+08:00', '2026-12-20T03:59:59Z'), isTrue);
      expect(BackupTime.isLater('2026-12-20T12:00:00+08:00', '2026-12-20T04:00:00Z'), isFalse);
    });

    test('an unreadable time is never later and never loses', () {
      expect(BackupTime.isLater('soon', '2026-12-20T04:00:00Z'), isFalse);
      expect(BackupTime.isLater('2026-12-20T04:00:00Z', ''), isFalse);
    });
  });
}
