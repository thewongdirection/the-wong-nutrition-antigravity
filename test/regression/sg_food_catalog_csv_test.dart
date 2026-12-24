// Built-in Singapore food catalog and the SG FoodID CSV importer
// (docs/SECURITY.md section 4).
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/data/sg_food_id_catalog.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';

const _header = 'Food Name,Serving,Energy (kcal),Protein (g),Carbohydrate (g),Total Fat (g)';

List<FoodItem> _parse(String body, {String header = _header, int maxRows = 200}) =>
    SgFoodIdCatalog.parseSgFoodIdCsv('$header\n$body', maxRows: maxRows);

void main() {
  group('built-in catalog', () {
    test('has the 55 documented dishes', () {
      expect(SgFoodIdCatalog.items, hasLength(55));
    });

    test('covers the 9 documented categories', () {
      expect(SgFoodIdCatalog.items.map((i) => i.category).toSet(), hasLength(9));
    });

    test('every id is unique and marks the item as built in', () {
      final ids = SgFoodIdCatalog.items.map((i) => i.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
      expect(ids.every((id) => id.startsWith('sgfid_')), isTrue);
    });

    test('every name is unique, so search results cannot collide', () {
      final names = SgFoodIdCatalog.items.map((i) => i.name.toLowerCase()).toList();
      expect(names.toSet(), hasLength(names.length));
    });

    test('every item has usable text and the SG FoodID source', () {
      for (final i in SgFoodIdCatalog.items) {
        expect(i.name.trim(), isNotEmpty);
        expect(i.name.length, lessThanOrEqualTo(160), reason: i.id);
        expect(i.servingLabel.trim(), isNotEmpty, reason: i.id);
        expect(i.servingLabel.length, lessThanOrEqualTo(80), reason: i.id);
        expect(i.category.trim(), isNotEmpty, reason: i.id);
        expect(i.source, FoodSource.sgFoodId, reason: i.id);
        expect(i.barcode, isEmpty, reason: i.id);
      }
    });

    test('every number is finite and inside the saved-food bounds', () {
      for (final i in SgFoodIdCatalog.items) {
        final map = i.toCustomFoodMap('u1');
        expect(map['calories'], i.calories, reason: i.id);
        expect(map['proteinG'], i.proteinG, reason: i.id);
        expect(map['carbsG'], i.carbsG, reason: i.id);
        expect(map['fatG'], i.fatG, reason: i.id);
        expect(map['fiberG'], i.fiberG, reason: i.id);
        expect(map['sugarG'], i.sugarG, reason: i.id);
        expect(map['sodiumMg'], i.sodiumMg, reason: i.id);
        expect(map['servingGrams'], i.servingGrams, reason: i.id);
        expect(i.servingGrams, greaterThan(0), reason: i.id);
      }
    });

    test('calories roughly agree with the macros (4/4/9 rule)', () {
      // Alcohol, fibre and rounding explain small gaps; a gap over 25% of the
      // stated calories (and over 40 kcal) points to a data-entry slip.
      final off = <String>[];
      for (final i in SgFoodIdCatalog.items) {
        final fromMacros = i.proteinG * 4 + i.carbsG * 4 + i.fatG * 9;
        final gap = (fromMacros - i.calories).abs();
        if (gap > 40 && gap > i.calories * 0.25) {
          off.add('${i.id}: stated ${i.calories}, macros give ${fromMacros.round()}');
        }
      }
      expect(off, isEmpty);
    });

    test('sugar never exceeds carbohydrate', () {
      for (final i in SgFoodIdCatalog.items) {
        expect(i.sugarG, lessThanOrEqualTo(i.carbsG + 0.5), reason: i.id);
      }
    });

    test('the attribution names the Health Promotion Board and its site', () {
      expect(SgFoodIdCatalog.attribution, contains('Health Promotion Board'));
      expect(SgFoodIdCatalog.attribution, contains('SG FoodID'));
      expect(Uri.parse(SgFoodIdCatalog.portalUrl).scheme, 'https');
    });
  });

  group('catalog search', () {
    test('an empty or blank query returns everything', () {
      expect(SgFoodIdCatalog.search(''), hasLength(55));
      expect(SgFoodIdCatalog.search('   '), hasLength(55));
    });

    test('is case-insensitive and ignores surrounding spaces', () {
      final a = SgFoodIdCatalog.search('chicken rice').map((i) => i.id).toList();
      final b = SgFoodIdCatalog.search('  CHICKEN   RICE ').map((i) => i.id).toList();
      expect(a, isNotEmpty);
      expect(b, a);
    });

    test('every word must match, in any order', () {
      final forward = SgFoodIdCatalog.search('chicken rice').map((i) => i.id).toSet();
      final reversed = SgFoodIdCatalog.search('rice chicken').map((i) => i.id).toSet();
      expect(reversed, forward);
      expect(SgFoodIdCatalog.search('chicken zzzz'), isEmpty);
    });

    test('matches on category and brand as well as name', () {
      final first = SgFoodIdCatalog.items.first;
      expect(SgFoodIdCatalog.search(first.category).map((i) => i.id), contains(first.id));
    });

    test('no match, emoji, right-to-left and very long queries return nothing safely', () {
      expect(SgFoodIdCatalog.search('zzzzqqqq'), isEmpty);
      expect(SgFoodIdCatalog.search('🍕🍕'), isEmpty);
      expect(SgFoodIdCatalog.search('شاورما'), isEmpty);
      expect(SgFoodIdCatalog.search('a' * 10000), isEmpty);
    });

    test('regular-expression characters in a query are plain text', () {
      for (final q in ['(', '[a-z', '.*', r'\d+', 'rice)', '^', r'$', '?']) {
        expect(() => SgFoodIdCatalog.search(q), returnsNormally, reason: q);
      }
      // "." must not act as a wildcard: no item name contains ".*".
      expect(SgFoodIdCatalog.search('.*'), isEmpty);
    });

    test('every item is found by its own full name', () {
      for (final i in SgFoodIdCatalog.items) {
        expect(
          SgFoodIdCatalog.search(i.name).map((r) => r.id),
          contains(i.id),
          reason: i.name,
        );
      }
    });
  });

  group('CSV import: happy path', () {
    test('reads the documented column set', () {
      final items = _parse('Fish Soup Bee Hoon,1 bowl,390,27,55,6.2');
      final f = items.single;
      expect(f.name, 'Fish Soup Bee Hoon');
      expect(f.servingLabel, '1 bowl');
      expect(f.calories, 390);
      expect(f.proteinG, 27);
      expect(f.carbsG, 55);
      expect(f.fatG, 6.2);
      expect(f.source, FoodSource.sgFoodId);
      expect(f.id, startsWith('sgfid_import_'));
    });

    test('columns may come in any order and any letter case', () {
      final items = SgFoodIdCatalog.parseSgFoodIdCsv(
        'TOTAL FAT (G),ENERGY (KCAL),FOOD NAME,PROTEIN (G),CARBOHYDRATE (G)\n'
        '5,200,Sample Dish,10,30',
      );
      final f = items.single;
      expect(f.name, 'Sample Dish');
      expect(f.calories, 200);
      expect(f.proteinG, 10);
      expect(f.carbsG, 30);
      expect(f.fatG, 5);
    });

    test('optional fibre, sugar and sodium columns are read when present', () {
      final items = SgFoodIdCatalog.parseSgFoodIdCsv(
        'Food Name,Energy (kcal),Dietary Fibre (g),Sugar (g),Sodium (mg)\n'
        'Sample Dish,200,3.5,12,480',
      );
      final f = items.single;
      expect(f.fiberG, 3.5);
      expect(f.sugarG, 12);
      expect(f.sodiumMg, 480);
    });

    test('Windows line endings and blank lines are handled', () {
      final items = SgFoodIdCatalog.parseSgFoodIdCsv(
        '$_header\r\n\r\nDish A,1 bowl,100,1,2,3\r\n\r\nDish B,1 bowl,200,4,5,6\r\n',
      );
      expect(items.map((i) => i.name), ['Dish A', 'Dish B']);
    });

    test('quoted fields keep commas and doubled quotes', () {
      final items = _parse('"Rice, with ""extra"" egg","1 plate, large",500,20,60,15');
      expect(items.single.name, 'Rice, with "extra" egg');
      expect(items.single.servingLabel, '1 plate, large');
      expect(items.single.calories, 500);
    });

    test('units after a number are ignored', () {
      final items = _parse('Sample Dish,1 bowl,390 kcal,27g,55 g,6.2g');
      expect(items.single.calories, 390);
      expect(items.single.proteinG, 27);
      expect(items.single.fatG, 6.2);
    });

    test('unicode names are kept', () {
      final items = _parse('海南鸡饭 🍗,1 盘,600,30,70,20\nشاورما,1,400,20,30,15');
      expect(items.map((i) => i.name), ['海南鸡饭 🍗', 'شاورما']);
    });

    test('each imported row gets its own id', () {
      final items = _parse([for (var i = 0; i < 50; i++) 'Dish $i,1,100,1,1,1'].join('\n'));
      expect(items.map((i) => i.id).toSet(), hasLength(50));
    });
  });

  group('CSV import: bad and partial input', () {
    test('empty, blank and header-only input give nothing', () {
      expect(SgFoodIdCatalog.parseSgFoodIdCsv(''), isEmpty);
      expect(SgFoodIdCatalog.parseSgFoodIdCsv('  \n \n'), isEmpty);
      expect(SgFoodIdCatalog.parseSgFoodIdCsv(_header), isEmpty);
    });

    test('without a name column or an energy column nothing is imported', () {
      expect(
        SgFoodIdCatalog.parseSgFoodIdCsv('Serving,Energy (kcal)\n1 bowl,100'),
        isEmpty,
      );
      expect(
        SgFoodIdCatalog.parseSgFoodIdCsv('Food Name,Protein (g)\nSample,10'),
        isEmpty,
      );
    });

    test('plain prose is not mistaken for a table', () {
      expect(
        SgFoodIdCatalog.parseSgFoodIdCsv('hello there\nthis is not a csv file'),
        isEmpty,
      );
    });

    test('rows with too few columns or an empty name are skipped, others kept', () {
      final items = _parse(
        'Only Name\n'
        ',1 bowl,100,1,1,1\n'
        '   ,1 bowl,100,1,1,1\n'
        'Good Dish,1 bowl,250,10,20,5',
      );
      expect(items.map((i) => i.name), ['Good Dish']);
    });

    test('a row with missing trailing macro columns reads them as zero', () {
      final items = _parse('Short Dish,1 bowl,250');
      expect(items.single.calories, 250);
      expect(items.single.proteinG, 0);
      expect(items.single.carbsG, 0);
      expect(items.single.fatG, 0);
    });

    test('a non-numeric energy cell reads as zero instead of failing', () {
      final items = _parse('Odd Dish,1 bowl,n/a,abc,--,?');
      expect(items.single.calories, 0);
      expect(items.single.proteinG, 0);
    });

    test('an empty serving cell falls back to 100g', () {
      expect(_parse('Dish,,100,1,1,1').single.servingLabel, '100g');
    });

    test('numbers beyond the bounds are clamped', () {
      final f = _parse('Huge Dish,1,99999999,99999,99999,99999').single;
      expect(f.calories, 10000);
      expect(f.proteinG, 1000);
      expect(f.carbsG, 2000);
      expect(f.fatG, 1000);
    });

    test('names and servings are cut to their limits', () {
      final f = _parse('${'N' * 500},${'S' * 500},100,1,1,1').single;
      expect(f.name.length, 160);
      expect(f.servingLabel.length, 80);
    });

    test('an unterminated quote does not throw or hang', () {
      expect(() => _parse('"Broken dish,1 bowl,100,1,1,1\nNext,1,2,3,4,5'), returnsNormally);
    });

    test('control characters are removed from names', () {
      expect(_parse('Di\x00sh\x07 A,1,100,1,1,1').single.name, 'Dish A');
    });
  });

  group('CSV import: formula injection', () {
    test('every leading formula character is stripped, however many', () {
      const names = [
        '=SUM(A1)',
        '+SUM(A1)',
        '-SUM(A1)',
        '@SUM(A1)',
        '==++--@@SUM(A1)',
        ' = + - @ SUM(A1)',
        '=\t=SUM(A1)',
      ];
      for (final n in names) {
        final f = _parse('"$n",1,100,1,1,1').single;
        expect(f.name, 'SUM(A1)', reason: n);
      }
    });

    test('formula characters inside a name are kept: only leading ones matter', () {
      expect(_parse('Half-boiled egg (2+1),1,100,1,1,1').single.name, 'Half-boiled egg (2+1)');
    });

    test('a name that is nothing but formula characters is skipped', () {
      expect(_parse('=+-@,1,100,1,1,1'), isEmpty);
    });

    test('the serving label is neutralised too', () {
      expect(_parse('Dish,"=1+1",100,1,1,1').single.servingLabel, '1+1');
    });

    // BUG: the formula strip runs before control characters are removed, so
    // a control character in front of "=" hides it from the strip and is
    // then deleted by cleanText, leaving a live formula as the food name.
    test('a control character in front of a formula does not let it through', () {
      for (final hidden in ['\x01', '\x00', '\x7F', '\x1F']) {
        final f = _parse('$hidden=HYPERLINK("https://example.invalid"),1,100,1,1,1').single;
        expect(
          f.name.startsWith(RegExp(r'[=+\-@]')),
          isFalse,
          reason: 'name is "${f.name}"',
        );
      }
    });
  });

  group('CSV import: caps', () {
    String rows(int n) => [for (var i = 0; i < n; i++) 'Dish $i,1,100,1,1,1'].join('\n');

    test('200 rows by default: 199, 200 and 201 rows', () {
      expect(_parse(rows(199)), hasLength(199));
      expect(_parse(rows(200)), hasLength(200));
      expect(_parse(rows(201)), hasLength(200));
    });

    test('a custom row cap is honoured, including zero', () {
      expect(_parse(rows(10), maxRows: 3), hasLength(3));
      expect(_parse(rows(10), maxRows: 0), isEmpty);
    });

    test('skipped rows count toward the cap, so the cap bounds the work done', () {
      final body = [for (var i = 0; i < 300; i++) ',1,100,1,1,1', 'Late Dish,1,100,1,1,1'].join('\n');
      expect(_parse(body), isEmpty);
    });

    test('input beyond 512 KB is cut off, not processed', () {
      final big = '$_header\n${'x' * (SgFoodIdCatalog.maxCsvBytes + 10)}\nLate Dish,1,100,1,1,1';
      final watch = Stopwatch()..start();
      final items = SgFoodIdCatalog.parseSgFoodIdCsv(big);
      watch.stop();
      expect(items.any((i) => i.name == 'Late Dish'), isFalse);
      expect(watch.elapsed.inSeconds, lessThan(5));
    });

    test('a very wide row does not blow up', () {
      final wide = 'Wide Dish,1,100,${List.filled(20000, '1').join(',')}';
      expect(_parse(wide).single.name, 'Wide Dish');
    });
  });
}
