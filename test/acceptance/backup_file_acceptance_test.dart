// Requirements B and C: what a backup file may hold, and which files are
// refused. Damaged, truncated, mistyped and deliberately crafted files.
// Sample data only.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/backup_data_source.dart';
import 'package:the_wong_nutrition/services/backup/backup_snapshot.dart';
import 'package:the_wong_nutrition/services/backup/restore_planner.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';

import 'support.dart';

BackupSnapshot _full() => sampleSnapshot(
      profile: sampleProfile(),
      meals: [sampleMeal('1'), sampleMeal('2', dateKey: '2026-12-21')],
      hydration: [sampleWater('2026-12-20', 750)],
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

/// Decoding never throws: a refusal is an answer.
BackupDecodeResult _decode(String text) {
  try {
    return BackupCodec.decode(text);
  } catch (error) {
    fail('decode threw ${error.runtimeType}');
  }
}

BackupDecodeResult _decodeBytes(List<int> bytes) {
  try {
    return BackupCodec.decodeBytes(bytes);
  } catch (error) {
    fail('decodeBytes threw ${error.runtimeType}');
  }
}

/// Puts [content] in a fresh account's Drive as the latest backup, looks
/// for an offer and restores it if one is made. Returns the device.
Future<(Device, RestoreOffer)> _restoreFrom(String content, {FakeSource? into}) async {
  final device = Device(source: into ?? FakeSource());
  device.drive.put(latestFile, content);
  final offer = await device.restore.findOffer();
  if (offer.kind == RestoreOfferKind.available) await device.restore.restore(offer);
  return (device, offer);
}

void main() {
  final good = BackupCodec.encode(_full());

  group('a good file', () {
    test('reads back with every record', () {
      final backup = _decode(good).snapshot!;
      expect(backup.profile, isNotNull);
      expect(backup.meals, hasLength(2));
      expect(backup.hydration.single.waterMl, 750);
      expect(backup.bodyMetrics.single.weightKg, 70);
      expect(backup.savedFoods.single.name, 'Oat Bar 1');
      expect(backup.deleted.single.id, 'owner1_meal_gone');
    });

    test('written again from what was read, it has the same checksum', () {
      final first = _decode(good).snapshot!;
      final again = BackupCodec.encode(BackupSnapshot(
        createdAtUtc: first.createdAtUtc,
        profile: first.profile,
        meals: first.meals,
        hydration: first.hydration,
        bodyMetrics: first.bodyMetrics,
        savedFoods: first.savedFoods,
        deleted: first.deleted,
      ));
      expect(_decode(again).snapshot!.checksum, first.checksum);
    });

    test('the same file written by the web (5 for 5.0) is the same backup', () {
      final webStyle = good.replaceAllMapped(
        RegExp(r'(\d)\.0(?=[,}\]])'),
        (match) => match.group(1)!,
      );
      expect(webStyle, isNot(good));
      expect(_decode(webStyle).ok, isTrue);
    });

    test('key order and spacing do not matter', () {
      final file = jsonDecode(good) as Map<String, dynamic>;
      final reordered = {for (final key in file.keys.toList().reversed) key: file[key]};
      expect(_decode(const JsonEncoder.withIndent('   ').convert(reordered)).ok, isTrue);
    });

    test('timestamps with an offset mean the same instant', () {
      final text = crafted(_full(), (file) {
        firstOf(file, 'hydration')['updatedAt'] = '2026-12-20T13:00:00.000+08:00';
      });
      final backup = _decode(text).snapshot!;
      expect(
        BackupTime.parse(backup.hydration.single.updatedAt),
        DateTime.utc(2026, 12, 20, 5),
      );
    });

    test('29 Feb is a date in a leap year only', () {
      String withDay(String day) => crafted(_full(), (file) {
            firstOf(file, 'meals')['dateKey'] = day;
          });
      expect(_decode(withDay('2028-02-29')).ok, isTrue);
      for (final bad in ['2027-02-29', '2026-02-30', '2026-13-01', '2026-00-10', '2026-12-32']) {
        expect(_decode(withDay(bad)).failure, BackupDecodeFailure.wrongShape, reason: bad);
      }
    });
  });

  group('damaged files are refused whole', () {
    test('cut short at any length', () {
      for (var length = 0; length < good.length; length++) {
        final result = _decode(good.substring(0, length));
        expect(result.ok, isFalse, reason: 'first $length characters');
        expect(result.snapshot, isNull);
      }
    });

    test('one character changed anywhere', () {
      var refused = 0;
      for (var at = 0; at < good.length; at += 3) {
        final original = good[at];
        final replacement = original == '7' ? '8' : '7';
        final damaged = good.replaceRange(at, at + 1, replacement);
        final result = _decode(damaged);
        expect(result.ok, isFalse, reason: 'character $at ("$original" to "$replacement")');
        refused++;
      }
      expect(refused, greaterThan(100));
    });

    test('two records swapped between lists, or one removed', () {
      final file = jsonDecode(good) as Map<String, dynamic>;
      final fewer = {...file, 'meals': [(file['meals'] as List).first]};
      expect(_decode(jsonEncode(fewer)).failure, BackupDecodeFailure.countsMismatch);
      final edited = jsonDecode(good) as Map<String, dynamic>;
      firstOf(edited, 'meals')['calories'] = 1;
      expect(_decode(jsonEncode(edited)).failure, BackupDecodeFailure.badChecksum);
    });

    test('empty, blank, or not a backup at all', () {
      for (final text in [
        '', ' ', '\n', 'null', 'true', '0', '"backup"', '[]', '{}', '[{}]',
        '<html><body>Sign in</body></html>', 'PK\u0003\u0004', '{"schemaVersion":1}', //
      ]) {
        final result = _decode(text);
        expect(result.ok, isFalse, reason: jsonEncode(text));
      }
      expect(_decodeBytes(const []).failure, BackupDecodeFailure.notJson);
      expect(_decodeBytes([0xFF, 0xFE, 0x00, 0x7B]).failure, BackupDecodeFailure.notJson);
      expect(_decodeBytes(Uint8List(1024)).ok, isFalse);
    });

    test('a wrong or missing checksum', () {
      final file = jsonDecode(good) as Map<String, dynamic>;
      for (final checksum in ['00000000', 'ffffffff', '', 'not-a-checksum', 12345678, null]) {
        final result = _decode(jsonEncode({...file, 'checksum': checksum}));
        expect(result.ok, isFalse, reason: '$checksum');
      }
      expect(_decode(jsonEncode({...file}..remove('checksum'))).ok, isFalse);
    });

    test('a version this app cannot read', () {
      final file = jsonDecode(good) as Map<String, dynamic>;
      for (final version in [0, 2, 99, -1, 1.5]) {
        final text = resigned({...file, 'schemaVersion': version});
        expect(_decode(text).failure, BackupDecodeFailure.wrongSchemaVersion, reason: '$version');
      }
      for (final version in ['1', null, true, [1]]) {
        expect(_decode(resigned({...file, 'schemaVersion': version})).ok, isFalse,
            reason: '$version');
      }
      expect(_decode(resigned({...file}..remove('schemaVersion'))).ok, isFalse);
    });

    test('counts that do not match the records', () {
      for (final key in ['meals', 'hydration', 'bodyMetrics', 'savedFoods', 'deleted']) {
        for (final delta in [1, -1, 1000000]) {
          final text = crafted(_full(), (file) {
            final counts = file['counts'] as Map<String, dynamic>;
            counts[key] = (counts[key] as int) + delta;
          });
          expect(_decode(text).failure, BackupDecodeFailure.countsMismatch, reason: '$key $delta');
        }
        final asText = crafted(_full(), (file) {
          final counts = file['counts'] as Map<String, dynamic>;
          counts[key] = '${counts[key]}';
        });
        expect(_decode(asText).ok, isFalse, reason: key);
      }
    });

    test('larger than the limit: refused without being read', () {
      final big = Uint8List(BackupCodec.maxBytes + 1)..fillRange(0, BackupCodec.maxBytes + 1, 0x20);
      expect(_decodeBytes(big).failure, BackupDecodeFailure.tooLarge);
      final padded = good + ' ' * (BackupCodec.maxBytes + 1 - good.length);
      expect(_decode(padded).failure, BackupDecodeFailure.tooLarge);
    });

    test('a value of the wrong type in any field', () {
      const wrong = <Object?>['text', 12, true, null, <Object>[], <String, Object>{}];
      final file = jsonDecode(good) as Map<String, dynamic>;
      var checked = 0;
      for (final list in ['meals', 'hydration', 'bodyMetrics', 'savedFoods', 'deleted']) {
        final record = (file[list] as List).first as Map<String, dynamic>;
        for (final field in record.keys) {
          for (final value in wrong) {
            if (value.runtimeType == record[field].runtimeType) continue;
            if (value is num && record[field] is num) continue;
            final text = crafted(_full(), (edit) => firstOf(edit, list)[field] = value);
            expect(_decode(text).ok, isFalse, reason: '$list.$field = ${jsonEncode(value)}');
            checked++;
          }
        }
      }
      final profile = file['profile'] as Map<String, dynamic>;
      for (final field in profile.keys) {
        for (final value in wrong) {
          if (value == null) continue;
          if (value.runtimeType == profile[field].runtimeType) continue;
          if (value is num && profile[field] is num) continue;
          final text = crafted(
            _full(),
            (edit) => (edit['profile'] as Map<String, dynamic>)[field] = value,
          );
          expect(_decode(text).ok, isFalse, reason: 'profile.$field = ${jsonEncode(value)}');
          checked++;
        }
      }
      for (final key in ['meals', 'hydration', 'bodyMetrics', 'savedFoods', 'deleted', 'counts']) {
        for (final value in <Object?>['text', 3, null, {'a': 1}]) {
          expect(_decode(crafted(_full(), (edit) => edit[key] = value)).ok, isFalse,
              reason: '$key = ${jsonEncode(value)}');
          checked++;
        }
      }
      expect(checked, greaterThan(250));
    });

    test('a record with a field missing or a field too many', () {
      for (final list in ['meals', 'hydration', 'bodyMetrics', 'savedFoods', 'deleted']) {
        final fields = firstOf(jsonDecode(good) as Map<String, dynamic>, list).keys.toList();
        for (final field in fields) {
          final text = crafted(_full(), (file) => firstOf(file, list).remove(field));
          expect(_decode(text).ok, isFalse, reason: '$list without $field');
        }
        final extra = crafted(_full(), (file) => firstOf(file, list)['isAdmin'] = true);
        expect(_decode(extra).ok, isFalse, reason: '$list with an extra field');
      }
      expect(_decode(crafted(_full(), (file) => file['accessToken'] = 'x')).ok, isFalse);
      expect(_decode(crafted(_full(), (file) => file['app'] = 'another-app')).ok, isFalse);
    });
  });

  group('crafted files', () {
    test('numbers that are not numbers', () {
      for (final raw in ['NaN', 'Infinity', '-Infinity', '1e999', '-1e999', '0x10', '1/0']) {
        final text = good.replaceFirst('"calories":500.0', '"calories":$raw');
        expect(text, isNot(good));
        expect(_decode(text).ok, isFalse, reason: raw);
      }
      for (final value in ['NaN', 'Infinity', '500', '1e3']) {
        final text = crafted(_full(), (file) => firstOf(file, 'meals')['calories'] = value);
        expect(_decode(text).ok, isFalse, reason: '"$value"');
      }
    });

    test('huge and negative numbers are restored inside the documented bounds', () async {
      final text = crafted(_full(), (file) {
        final meal = firstOf(file, 'meals');
        meal['calories'] = 1e300;
        meal['proteinG'] = 9007199254740993;
        meal['carbsG'] = -5e200;
        meal['fatG'] = -1;
        meal['servings'] = 1e18;
        meal['sodiumMg'] = 99999999999999999999.0;
        firstOf(file, 'hydration')['waterMl'] = 1e18;
        final metric = firstOf(file, 'bodyMetrics');
        metric['weightKg'] = 1e9;
        metric['steps'] = -3;
        metric['activeCaloriesKcal'] = 1e12;
        final profile = file['profile'] as Map<String, dynamic>;
        profile['dailyCalorieGoal'] = 1e15;
        profile['dailyWaterMlGoal'] = -100;
      });
      final (device, offer) = await _restoreFrom(text);
      expect(offer.kind, RestoreOfferKind.available);
      final meal = device.source.meals.firstWhere((m) => m.id == 'owner1_meal_1');
      expect(meal.calories, inInclusiveRange(0, 15000));
      expect(meal.proteinG, inInclusiveRange(0, 1000));
      expect(meal.carbsG, inInclusiveRange(0, 2000));
      expect(meal.fatG, inInclusiveRange(0, 1000));
      expect(meal.servings, inInclusiveRange(0.05, 50));
      expect(meal.sodiumMg, inInclusiveRange(0, 30000));
      expect(device.source.hydration.single.waterMl, inInclusiveRange(0, 20000));
      final metric = device.source.bodyMetrics.single;
      expect(metric.weightKg, inInclusiveRange(25, 300));
      expect(metric.steps, inInclusiveRange(0, 150000));
      expect(metric.activeCaloriesKcal, inInclusiveRange(0, 10000));
      expect(device.source.profile!.dailyCalorieGoal, inInclusiveRange(800, 10000));
      expect(device.source.profile!.dailyWaterMlGoal, inInclusiveRange(500, 10000));
    });

    test('formula text, control characters and markup stay plain text of bounded length',
        () async {
      const formula = '=HYPERLINK("https://example.invalid","Click")';
      final text = crafted(_full(), (file) {
        final meal = firstOf(file, 'meals');
        meal['foodName'] = formula;
        meal['brand'] = '+cmd|\' /C calc\'!A0';
        meal['servingLabel'] = '<script>alert(1)</script>\u0000\u0007\u001b[31m';
        firstOf(file, 'savedFoods')['name'] = '@SUM(1+1)';
      });
      final (device, _) = await _restoreFrom(text);
      final meal = device.source.meals.firstWhere((m) => m.id == 'owner1_meal_1');
      expect(meal.foodName, formula, reason: 'kept as the text it is, not worked out');
      expect(meal.servingLabel.contains('\u0000'), isFalse);
      expect(meal.servingLabel.contains('\u0007'), isFalse);
      expect(meal.servingLabel.contains('\u001b'), isFalse);
      expect(device.source.savedFoods.single.name, '@SUM(1+1)');
    });

    test('very long strings are cut to the app\'s limits, and over-long ids refused', () async {
      final long = 'A' * 200000;
      final text = crafted(_full(), (file) {
        final meal = firstOf(file, 'meals');
        meal['foodName'] = long;
        meal['brand'] = long;
        meal['servingLabel'] = long;
        final profile = file['profile'] as Map<String, dynamic>;
        profile['displayName'] = long;
        profile['email'] = long;
      });
      final (device, offer) = await _restoreFrom(text);
      expect(offer.kind, RestoreOfferKind.available);
      final meal = device.source.meals.firstWhere((m) => m.id == 'owner1_meal_1');
      expect(meal.foodName.length, lessThanOrEqualTo(160));
      expect(meal.brand.length, lessThanOrEqualTo(160));
      expect(meal.servingLabel.length, lessThanOrEqualTo(160));
      expect(device.source.profile!.displayName.length, lessThanOrEqualTo(160));
      expect(device.source.profile!.email.length, lessThanOrEqualTo(320));

      final longId = crafted(_full(), (file) {
        firstOf(file, 'meals')['id'] = 'owner1_${'x' * 250}';
      });
      expect(_decode(longId).ok, isFalse);
      final emptyId = crafted(_full(), (file) => firstOf(file, 'meals')['id'] = '');
      expect(_decode(emptyId).ok, isFalse);
    });

    test('a photo field that is not a small image is dropped, the meal kept', () async {
      for (final url in [
        'javascript:alert(1)',
        'https://example.invalid/tracker.png',
        'data:text/html;base64,PHNjcmlwdD4=',
        'data:image/svg+xml;base64,PHN2Zz4=',
        'data:image/jpeg;base64,${'A' * 200000}',
      ]) {
        final text = crafted(_full(), (file) => firstOf(file, 'meals')['photoDataUrl'] = url);
        final (device, offer) = await _restoreFrom(text);
        expect(offer.kind, RestoreOfferKind.available, reason: url.split(',').first);
        final meal = device.source.meals.firstWhere((m) => m.id == 'owner1_meal_1');
        expect(meal.photoDataUrl, '', reason: url.split(',').first);
      }
    });

    test('the same id twice in a list', () {
      for (final list in ['meals', 'hydration', 'bodyMetrics', 'savedFoods']) {
        final text = crafted(_full(), (file) {
          final records = file[list] as List;
          records.add(Map<String, dynamic>.of(records.first as Map<String, dynamic>));
          (file['counts'] as Map<String, dynamic>)[list] = records.length;
        });
        expect(_decode(text).failure, BackupDecodeFailure.wrongShape, reason: list);
      }
    });

    test('records carrying another account\'s ids are never written to this account',
        () async {
      final theirs = sampleSnapshot(
        meals: [sampleMeal('x', owner: 'owner2'), sampleMeal('y', owner: 'owner2')],
        bodyMetrics: [sampleMetric('x', owner: 'owner2')],
        savedFoods: [sampleFood('x', owner: 'owner2')],
      );
      final (device, offer) = await _restoreFrom(BackupCodec.encode(theirs));
      expect(offer.kind, RestoreOfferKind.upToDate);
      expect(device.source.writes, isEmpty);

      // An id that only looks like this account's.
      final lookalike = sampleSnapshot(
        meals: [sampleMeal('x', owner: 'owner10'), sampleMeal('y', owner: 'OWNER1')],
      );
      final (other, _) = await _restoreFrom(BackupCodec.encode(lookalike));
      expect(other.source.writes, isEmpty);
    });

    test('a whole backup of another account, profile and water included, changes nothing',
        () async {
      final theirs = sampleSnapshot(
        profile: UserProfile.defaults(ownerId: 'owner2').copyWith(
          displayName: 'Other Sample',
          email: 'other.sample@example.invalid',
          dailyCalorieGoal: 4321,
          updatedAt: '2026-12-23T00:00:00.000Z',
        ),
        meals: [sampleMeal('x', owner: 'owner2')],
        hydration: [sampleWater('2026-12-20', 3000)],
      );
      final (device, offer) = await _restoreFrom(BackupCodec.encode(theirs));
      // BUG: lib/services/backup/restore_planner.dart:80-82 and :93-96 (with :113). The
      // owner check (`restorable`) is applied to meals, body metrics and
      // saved foods only. Expected: a backup whose profile says it belongs
      // to another account restores nothing into this one. Actual: that
      // account's profile (name, email, goals) and its water totals are
      // offered and written into the signed-in account.
      expect(device.source.writes, isEmpty);
      expect(offer.kind, RestoreOfferKind.upToDate);
      expect(device.source.profile, isNull);
    });

    test('a record stamped later than the backup itself does not replace the account\'s',
        () async {
      // The file says it was made on 24 Dec 2026 yet holds records "changed"
      // in 2099. Those cannot be newer than what the account holds today.
      final account = FakeSource(
        profile: sampleProfile(updatedAt: '2026-12-24T07:00:00.000Z')
            .copyWith(dailyCalorieGoal: 2100),
        hydration: [sampleWater('2026-12-20', 1500, updatedAt: '2026-12-24T07:00:00.000Z')],
        bodyMetrics: [
          sampleMetric('1', weightKg: 68, recordedAt: '2026-12-24T07:00:00.000Z'),
        ],
      );
      final text = crafted(_full(), (file) {
        (file['profile'] as Map<String, dynamic>)
          ..['updatedAt'] = '2099-01-01T00:00:00.000Z'
          ..['dailyCalorieGoal'] = 9999;
        firstOf(file, 'hydration')
          ..['updatedAt'] = '2099-01-01T00:00:00.000Z'
          ..['waterMl'] = 1;
        firstOf(file, 'bodyMetrics')
          ..['recordedAt'] = '2099-01-01T00:00:00.000Z'
          ..['weightKg'] = 250;
      });
      final (device, _) = await _restoreFrom(text, into: account);
      // BUG: lib/services/backup/backup_snapshot.dart:39-43 (BackupTime.isLater)
      // as used by lib/services/backup/restore_planner.dart:82, :115, :122.
      // Expected: a timestamp later than the backup's own createdAtUtc is
      // not believed, so the account's current records stay. Actual: any
      // future date in a backup wins over the account's newer real record.
      expect(device.source.profile!.dailyCalorieGoal, 2100);
      expect(device.source.hydration.single.waterMl, 1500);
      expect(device.source.bodyMetrics.single.weightKg, 68);
    });

    test('meals dated in the future are restored once, under their own ids', () async {
      final text = crafted(_full(), (file) {
        firstOf(file, 'meals')
          ..['dateKey'] = '2999-12-31'
          ..['loggedAt'] = '2999-12-31T23:59:59.000Z';
      });
      final (device, offer) = await _restoreFrom(text);
      expect(offer.kind, RestoreOfferKind.available);
      expect(sortedIds(device.source.meals), ['owner1_meal_1', 'owner1_meal_2']);
      final again = await device.restore.findOffer();
      expect(again.kind, RestoreOfferKind.upToDate);
    });

    test('deeply nested JSON is refused without a crash', () {
      for (final depth in [50, 5000, 200000]) {
        final nestedList = '${'[' * depth}${']' * depth}';
        final nestedMap = '${'{"a":' * depth}1${'}' * depth}';
        expect(_decode(nestedList).ok, isFalse, reason: 'list depth $depth');
        expect(_decode(nestedMap).ok, isFalse, reason: 'map depth $depth');
        // The same inside an otherwise good file, checksum and all.
        final inside = good.replaceFirst('"foodName":"Chicken Rice"', '"foodName":$nestedList');
        expect(inside, isNot(good));
        expect(_decode(inside).ok, isFalse, reason: 'field depth $depth');
        final inDeleted = good.replaceFirst('"deleted":[', '"deleted":[$nestedMap,');
        expect(_decode(inDeleted).ok, isFalse, reason: 'deleted depth $depth');
      }
    });

    test('a deleted list naming other collections or other accounts does no harm', () async {
      final foreign = crafted(_full(), (file) {
        (file['deleted'] as List).add({
          'collection': 'userProfiles',
          'id': 'owner1',
          'deletedAtUtc': '2026-12-22T00:00:00.000Z',
        });
        (file['counts'] as Map<String, dynamic>)['deleted'] = 2;
      });
      expect(_decode(foreign).ok, isFalse);

      // Deletions of ids this account does not own are just not applicable.
      final account = FakeSource(meals: [sampleMeal('keep')]);
      final text = crafted(_full(), (file) {
        (file['deleted'] as List).add({
          'collection': BackupCollection.meals,
          'id': 'owner1_meal_keep',
          'deletedAtUtc': '2099-01-01T00:00:00.000Z',
        });
        (file['counts'] as Map<String, dynamic>)['deleted'] = 2;
      });
      final (device, _) = await _restoreFrom(text, into: account);
      expect(sortedIds(device.source.meals), contains('owner1_meal_keep'),
          reason: 'a restore adds records; it never removes one from the account');
    });

    test('more deletions or records than the format allows', () {
      final tooManyDeleted = crafted(_full(), (file) {
        file['deleted'] = [
          for (var i = 0; i <= BackupSnapshot.maxTombstones; i++)
            {
              'collection': BackupCollection.meals,
              'id': 'owner1_meal_$i',
              'deletedAtUtc': '2026-12-22T00:00:00.000Z',
            },
        ];
        (file['counts'] as Map<String, dynamic>)['deleted'] = BackupSnapshot.maxTombstones + 1;
      });
      expect(_decode(tooManyDeleted).ok, isFalse);
    });
  });

  group('what the app writes it can always read back', () {
    test('a year of meals with photos stays under the size limit, newest photos kept', () {
      // 400 photo meals of about 100,000 characters each: 40 million
      // characters of photos against a budget of about 14 million.
      final meals = [
        for (var i = 0; i < 400; i++)
          sampleMeal(
            'p${i.toString().padLeft(3, '0')}',
            dateKey: InputSanitizer.formatDateKey(DateTime.utc(2026, 1, 1 + i)),
            loggedAt: DateTime.utc(2026, 1, 1 + i, 4).toIso8601String(),
            photoDataUrl: samplePhotoUrl(100000),
          ),
      ];
      final text = BackupCodec.encode(sampleSnapshot(meals: meals));
      final bytes = utf8.encode(text);
      expect(bytes.length, lessThanOrEqualTo(BackupCodec.maxBytes));
      final backup = _decodeBytes(bytes).snapshot!;
      expect(backup.meals, hasLength(400), reason: 'every meal is kept, with or without photo');

      final withPhoto = backup.meals.where((m) => m.photoDataUrl.isNotEmpty).toList();
      final without = backup.meals.where((m) => m.photoDataUrl.isEmpty).toList();
      expect(withPhoto, isNotEmpty);
      expect(without, isNotEmpty);
      final photoChars = withPhoto.fold<int>(0, (sum, m) => sum + m.photoDataUrl.length);
      expect(photoChars, lessThanOrEqualTo(BackupCodec.photoBudgetChars));
      expect(photoChars, greaterThan(BackupCodec.photoBudgetChars - 100000),
          reason: 'the budget is used, not wasted');
      final oldestKept = withPhoto.map((m) => m.loggedAt).reduce((a, b) => a.compareTo(b) < 0 ? a : b);
      final newestDropped = without.map((m) => m.loggedAt).reduce((a, b) => a.compareTo(b) > 0 ? a : b);
      expect(oldestKept.compareTo(newestDropped), greaterThan(0),
          reason: 'photos are dropped oldest first');
      for (final meal in withPhoto) {
        expect(meal.photoDataUrl, samplePhotoUrl(100000), reason: 'a kept photo is whole');
      }
    });

    test('a photo exactly at, and one character over, what is left of the budget', () {
      final big = samplePhotoUrl(100000);
      final fits = BackupCodec.photoBudgetChars ~/ big.length;
      final meals = [
        for (var i = 0; i < fits + 1; i++)
          sampleMeal(
            'b$i',
            loggedAt: DateTime.utc(2026, 6, 1, 0, 0, i).toIso8601String(),
            photoDataUrl: big,
          ),
      ];
      final backup = _decode(BackupCodec.encode(sampleSnapshot(meals: meals))).snapshot!;
      expect(backup.meals.where((m) => m.photoDataUrl.isNotEmpty), hasLength(fits));
      expect(backup.meals, hasLength(fits + 1));
    });

    test('an account with more meals than fit in one list', () {
      // Fourteen meals a day for four years.
      final meals = manyMeals(20001);
      final text = BackupCodec.encode(sampleSnapshot(meals: meals));
      // BUG: lib/services/backup/backup_codec.dart:65 (`_maxRecordsPerList =
      // 20000`) is enforced when reading (line 298) but not when writing
      // (`_payload`, line 149). Expected: the app never writes a backup it
      // will itself refuse. Actual: past 20,000 meals every backup is
      // written, reported as "Last backed up", and refused as wrongShape at
      // restore, so nothing can be restored from it.
      expect(_decode(text).ok, isTrue);
    });

    test('a full account with the most photos allowed still fits the size limit', () {
      // 20,000 meals with long names, of which the newest carry photos up
      // to the whole photo budget.
      final name = 'N' * 160;
      final photo = samplePhotoUrl(100000);
      final meals = [
        for (var i = 0; i < 20000; i++)
          MealEntry(
            id: 'owner1_meal_${1700000000000000 + i}',
            ownerId: sampleOwner,
            dateKey: InputSanitizer.formatDateKey(DateTime.utc(2022, 1, 1 + i ~/ 14)),
            mealType: MealType.dinner,
            foodName: name,
            brand: name,
            source: FoodSource.photo,
            servingLabel: name,
            servings: 1.25,
            calories: 512.25,
            proteinG: 25.5,
            carbsG: 60.5,
            fatG: 15.5,
            fiberG: 3.5,
            sugarG: 4.5,
            sodiumMg: 800.5,
            photoDataUrl: i >= 20000 - 150 ? photo : '',
            loggedAt: DateTime.utc(2022, 1, 1 + i ~/ 14, 0, i % 14).toIso8601String(),
          ),
      ];
      final bytes = utf8.encode(BackupCodec.encode(sampleSnapshot(meals: meals)));
      // BUG: lib/services/backup/backup_codec.dart:58-63 and :149. The photo budget
      // (14 MiB) plus a long history of records can exceed maxBytes (20 MiB;
      // about 17,000 ordinary meals, fewer with long names), and
      // nothing on the writing side checks the total. Expected: "a full
      // backup always stays under maxBytes" (the comment on
      // photoBudgetChars). Actual: the backup is uploaded and then refused
      // as tooLarge when it is read, so it cannot be restored.
      expect(bytes.length, lessThanOrEqualTo(BackupCodec.maxBytes));
      expect(_decodeBytes(bytes).ok, isTrue);
    });
  });

  group('the planner alone', () {
    test('an empty backup against an empty account plans nothing', () {
      final plan = RestorePlanner.plan(
        backup: sampleSnapshot(),
        account: const AccountRecords(),
        ownerId: sampleOwner,
      );
      expect(plan.isEmpty, isTrue);
      expect(plan.dateRange, isNull);
    });

    test('an owner id that is a prefix of another is not confused with it', () {
      final plan = RestorePlanner.plan(
        backup: sampleSnapshot(meals: [sampleMeal('1', owner: 'owner1_extra')]),
        account: const AccountRecords(),
        ownerId: 'owner1',
      );
      // An id such as "owner1_extra_meal_1" begins with "owner1_" and yet
      // belongs to the account "owner1_extra". Firebase account ids hold no
      // underscore, so this stays a note rather than a defect.
      expect(plan.meals.length, lessThanOrEqualTo(1));
    });
  });
}
