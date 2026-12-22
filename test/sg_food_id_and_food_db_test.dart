import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:the_wong_nutrition/data/sg_food_id_catalog.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/food_database_service.dart';

void main() {
  group('HPB SG FoodID catalog & CSV security', () {
    test('contains local Singapore dishes and proper HPB attribution', () {
      expect(SgFoodIdCatalog.items.length, greaterThanOrEqualTo(40));
      expect(SgFoodIdCatalog.attribution, contains('SG FoodID'));
      expect(SgFoodIdCatalog.attribution, contains('pphtpc.hpb.gov.sg/web/sgfoodid'));

      final chicken = SgFoodIdCatalog.search('chicken rice');
      expect(chicken, isNotEmpty);
      expect(chicken.first.source, FoodSource.sgFoodId);

      final kopi = SgFoodIdCatalog.search('kopi kosong');
      expect(kopi, isNotEmpty);
      expect(kopi.first.nutriGrade, isNotEmpty);
    });

    test('CSV importer neutralizes spreadsheet formula injection (=, +, -, @)', () {
      const maliciousCsv = '''
Food Name,Serving,Energy (kcal),Protein (g),Carbohydrate (g),Total Fat (g),Sodium (mg)
"=HYPERLINK(""http://evil.example"",""Laksa"")",1 bowl,610,21,64,30,1900
+CMD|' /C calc'!A0,1 cup,120,4,20,2,50
"Kaya Toast, Less Butter",2 slices,250,6,38,8,290
''';
      final items = SgFoodIdCatalog.parseSgFoodIdCsv(maliciousCsv);
      expect(items.length, 3);
      for (final item in items) {
        expect(item.name.startsWith('='), isFalse);
        expect(item.name.startsWith('+'), isFalse);
        expect(item.name.startsWith('-'), isFalse);
        expect(item.name.startsWith('@'), isFalse);
      }
      expect(items[2].name, 'Kaya Toast, Less Butter');
      expect(items[2].calories, 250);
    });

    test('CSV importer enforces row cap to prevent DoS', () {
      final rows = List.generate(
        50,
        (i) => 'Dish $i,1 serving,${200 + i},10,30,5',
      ).join('\n');
      final csv = 'Food Name,Serving,Energy (kcal),Protein,Carbohydrate,Total Fat\n$rows';
      final items = SgFoodIdCatalog.parseSgFoodIdCsv(csv, maxRows: 10);
      expect(items.length, 10);
    });
  });

  group('FoodDatabaseService & Open Food Facts barcode lookup', () {
    test('blocks SSRF/malicious barcode BEFORE making any HTTP request', () async {
      int calls = 0;
      final mockClient = MockClient((req) async {
        calls++;
        return http.Response('{}', 200);
      });
      final service = FoodDatabaseService(client: mockClient);
      final res = await service.lookupBarcode(
        '../../admin/keys',
        savedFoods: const [],
      );
      expect(calls, 0);
      expect(res.item, isNull);
      expect(res.error, isNotNull);
    });

    test('returns cached barcode item without network call', () async {
      int calls = 0;
      final mockClient = MockClient((req) async {
        calls++;
        return http.Response('{}', 500);
      });
      final service = FoodDatabaseService(client: mockClient);
      const cached = FoodItem(
        id: 'bc_1',
        name: 'Pokka Jasmine Green Tea',
        brand: 'Pokka',
        barcode: '8888021200018',
        source: FoodSource.openFoodFacts,
        servingLabel: '500ml',
        calories: 110,
        proteinG: 0,
        carbsG: 27,
        fatG: 0,
      );
      final res = await service.lookupBarcode(
        '8888021200018',
        savedFoods: const [cached],
      );
      expect(calls, 0);
      expect(res.fromCache, isTrue);
      expect(res.item?.name, 'Pokka Jasmine Green Tea');
    });

    test('parses live Open Food Facts v2 barcode JSON accurately', () async {
      final mockClient = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'status': 1,
            'product': {
              'code': '9556001215064',
              'product_name': 'Milo Activ-Go',
              'brands': 'Nestle',
              'serving_size': '1 packet (200ml)',
              'serving_quantity': 200,
              'nutriscore_grade': 'b',
              'nutriments': {
                'energy-kcal_serving': 134,
                'proteins_serving': 4.4,
                'carbohydrates_serving': 20.6,
                'fat_serving': 3.8,
                'sodium_serving': 0.08,
              },
            },
          }),
          200,
        );
      });
      final service = FoodDatabaseService(client: mockClient);
      final res = await service.lookupBarcode(
        '9556001215064',
        savedFoods: const [],
      );
      expect(res.error, isNull);
      expect(res.item, isNotNull);
      expect(res.item!.name, 'Milo Activ-Go');
      expect(res.item!.calories, 134);
      expect(res.item!.proteinG, 4.4);
      expect(res.item!.sodiumMg, closeTo(80, 0.1));
      expect(res.item!.nutriGrade, 'B');
    });
  });
}
