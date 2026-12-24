// FoodDatabaseService: local search, Open Food Facts parsing, barcode lookup
// and live search, including malformed answers, HTTP errors and timeouts.
// Every client is a fake; nothing here reaches the network.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/food_database_service.dart';

import 'support.dart';

FoodItem? _parse(Map<String, dynamic> product, {String fallbackBarcode = ''}) =>
    FoodDatabaseService.parseOpenFoodFactsProduct(product, fallbackBarcode: fallbackBarcode);

Future<BarcodeLookupResult> _lookup(
  http.Client client,
  String code, {
  List<FoodItem> saved = const [],
}) {
  final service = FoodDatabaseService(client: client);
  return service.lookupBarcode(code, savedFoods: saved);
}

void main() {
  group('searchLocal', () {
    final service = FoodDatabaseService(client: forbiddenClient());
    final saved = [
      sampleFood(id: 's1', name: 'Grandma Soup', brand: 'Home'),
      sampleFood(id: 's2', name: 'Oat Bar', brand: 'Sample Brand', barcode: '12345678'),
    ];

    test('an empty query lists saved foods first, then the whole catalog', () {
      final all = service.searchLocal(query: '', savedFoods: saved);
      expect(all.take(2).map((f) => f.id), ['s1', 's2']);
      expect(all, hasLength(57));
    });

    test('the source filter narrows to saved foods or the catalog', () {
      expect(
        service.searchLocal(query: '', savedFoods: saved, sourceFilter: FoodSource.custom),
        hasLength(2),
      );
      expect(
        service.searchLocal(query: '', savedFoods: saved, sourceFilter: FoodSource.sgFoodId),
        hasLength(55),
      );
    });

    test('saved foods match on name, brand and barcode', () {
      List<String> ids(String q) =>
          service.searchLocal(query: q, savedFoods: saved, sourceFilter: FoodSource.custom)
              .map((f) => f.id)
              .toList();
      expect(ids('grandma'), ['s1']);
      expect(ids('SAMPLE BRAND'), ['s2']);
      expect(ids('12345678'), ['s2']);
      expect(ids('oat sample'), ['s2']);
      expect(ids('oat grandma'), isEmpty);
    });

    test('two saved foods with the same name and no barcode show once', () {
      final twins = [
        sampleFood(id: 'a', name: 'Twin Dish'),
        sampleFood(id: 'b', name: 'twin dish'),
      ];
      final hits = service.searchLocal(
        query: 'twin',
        savedFoods: twins,
        sourceFilter: FoodSource.custom,
      );
      expect(hits, hasLength(1));
    });

    test('the same name with different barcodes shows both', () {
      final pair = [
        sampleFood(id: 'a', name: 'Twin Dish', barcode: '11112222'),
        sampleFood(id: 'b', name: 'Twin Dish', barcode: '33334444'),
      ];
      expect(service.searchLocal(query: 'twin', savedFoods: pair), hasLength(2));
    });

    test('unicode and emoji queries match saved foods', () {
      final foods = [sampleFood(id: 'u', name: '海南鸡饭 🍗')];
      expect(service.searchLocal(query: '鸡饭', savedFoods: foods).single.id, 'u');
      expect(service.searchLocal(query: '🍗', savedFoods: foods).single.id, 'u');
    });

    test('a 10,000 character query returns nothing and does not throw', () {
      expect(service.searchLocal(query: 'q' * 10000, savedFoods: saved), isEmpty);
    });

    test('searching 2,000 saved foods is quick', () {
      final many = [
        for (var i = 0; i < 2000; i++) sampleFood(id: 'm$i', name: 'Dish number $i'),
      ];
      final watch = Stopwatch()..start();
      final hits = service.searchLocal(query: 'number 1999', savedFoods: many);
      watch.stop();
      expect(hits.single.id, 'm1999');
      expect(watch.elapsedMilliseconds, lessThan(1000));
    });
  });

  group('parseOpenFoodFactsProduct: values', () {
    test('per-100g values are used as they are when there is no serving energy', () {
      final f = _parse(offProduct())!;
      expect(f.name, 'Sample Crackers');
      expect(f.brand, 'Sample Brand');
      expect(f.barcode, '1234567890123');
      expect(f.id, 'off_1234567890123');
      expect(f.source, FoodSource.openFoodFacts);
      expect(f.servingLabel, '100g');
      expect(f.servingGrams, 100);
      expect(f.calories, 450);
      expect(f.proteinG, 9);
      expect(f.carbsG, 70);
      expect(f.fatG, 15);
    });

    test('per-serving values win when serving energy is present', () {
      final f = _parse(
        offProduct(
          servingQuantity: 30,
          servingSize: '30 g (4 crackers)',
          nutriments: {
            'energy-kcal_100g': 450,
            'energy-kcal_serving': 135,
            'proteins_100g': 9,
            'proteins_serving': 2.7,
            'carbohydrates_serving': 21,
            'fat_serving': 4.5,
          },
        ),
      )!;
      expect(f.calories, 135);
      expect(f.proteinG, 2.7);
      expect(f.carbsG, 21);
      expect(f.fatG, 4.5);
      expect(f.servingLabel, '30 g (4 crackers)');
      expect(f.servingGrams, 30);
    });

    test('a per-serving macro that is missing is scaled from per-100g', () {
      final f = _parse(
        offProduct(
          servingQuantity: 50,
          nutriments: {
            'energy-kcal_serving': 200,
            'proteins_100g': 10,
            'carbohydrates_100g': 60,
            'fat_100g': 20,
          },
        ),
      )!;
      expect(f.proteinG, 5);
      expect(f.carbsG, 30);
      expect(f.fatG, 10);
    });

    test('with serving energy but no serving size text the label states the grams', () {
      final f = _parse(
        offProduct(servingQuantity: 45, nutriments: {'energy-kcal_serving': 100}),
      )!;
      expect(f.servingLabel, '1 serving (45g)');
    });

    test('kilojoules are converted when kcal is missing', () {
      final f = _parse(offProduct(nutriments: {'energy_100g': 1883}))!;
      expect(f.calories, closeTo(450, 0.2));
    });

    test('sodium in grams becomes milligrams', () {
      final f = _parse(
        offProduct(nutriments: {'energy-kcal_100g': 100, 'sodium_100g': 0.48}),
      )!;
      expect(f.sodiumMg, closeTo(480, 0.001));
    });

    test('fibre and sugar are read', () {
      final f = _parse(
        offProduct(
          nutriments: {'energy-kcal_100g': 100, 'fiber_100g': 3.2, 'sugars_100g': 7.5},
        ),
      )!;
      expect(f.fiberG, 3.2);
      expect(f.sugarG, 7.5);
    });

    test('numbers sent as strings are accepted', () {
      final f = _parse(
        offProduct(
          servingQuantity: '30',
          nutriments: {
            'energy-kcal_100g': '450',
            'proteins_100g': '9.5',
            'carbohydrates_100g': '70',
            'fat_100g': '15',
          },
        ),
      )!;
      expect(f.calories, 450);
      expect(f.proteinG, 9.5);
    });

    test('Nutri-Score letters a to e are shown in capitals; anything else is dropped', () {
      for (final g in ['a', 'b', 'c', 'd', 'e']) {
        expect(_parse(offProduct(grade: g))!.nutriGrade, g.toUpperCase());
      }
      for (final g in ['unknown', 'not-applicable', 'f', '', 'ab']) {
        expect(_parse(offProduct(grade: g))!.nutriGrade, '', reason: g);
      }
    });
  });

  group('parseOpenFoodFactsProduct: malformed and hostile', () {
    test('no name, blank name or a name of the wrong type gives nothing', () {
      expect(_parse({'nutriments': <String, dynamic>{}}), isNull);
      expect(_parse(offProduct(name: '')), isNull);
      expect(_parse(offProduct(name: '   ')), isNull);
      expect(_parse({'product_name': 42, 'nutriments': <String, dynamic>{}}), isNull);
      expect(_parse({'product_name': ['x'], 'nutriments': <String, dynamic>{}}), isNull);
    });

    test('missing nutriments, or nutriments of the wrong type, gives nothing', () {
      expect(_parse({'product_name': 'X'}), isNull);
      expect(_parse({'product_name': 'X', 'nutriments': null}), isNull);
      expect(_parse({'product_name': 'X', 'nutriments': 'lots'}), isNull);
      expect(_parse({'product_name': 'X', 'nutriments': <dynamic>[]}), isNull);
    });

    test('negative, huge and non-numeric nutrient values end up inside the bounds', () {
      final f = _parse(
        offProduct(
          nutriments: {
            'energy-kcal_100g': -50,
            'proteins_100g': 1e12,
            'carbohydrates_100g': 'lots',
            'fat_100g': null,
            'fiber_100g': true,
            'sugars_100g': ['x'],
            'sodium_100g': 99999,
          },
        ),
      )!;
      expect(f.calories, 0);
      expect(f.proteinG, 1000);
      expect(f.carbsG, 0);
      expect(f.fatG, 0);
      expect(f.fiberG, 0);
      expect(f.sugarG, 0);
      expect(f.sodiumMg, 30000);
    });

    test('"NaN" and "Infinity" strings are ignored', () {
      final f = _parse(
        offProduct(
          nutriments: {
            'energy-kcal_100g': 'NaN',
            'proteins_100g': 'Infinity',
            'fat_100g': '-Infinity',
            'carbohydrates_100g': '1e999',
          },
        ),
      )!;
      for (final v in [f.calories, f.proteinG, f.fatG, f.carbsG]) {
        expect(v.isFinite, isTrue);
        expect(v, 0);
      }
    });

    test('a serving quantity of zero, negative or nonsense never divides or scales wildly', () {
      for (final q in <Object?>[0, -30, 'abc', double.nan, 1e12, null]) {
        final f = _parse(
          offProduct(
            servingQuantity: q,
            nutriments: {'energy-kcal_serving': 120, 'proteins_100g': 10},
          ),
        )!;
        expect(f.servingGrams, inInclusiveRange(1, 5000), reason: '$q');
        expect(f.proteinG.isFinite, isTrue);
        expect(f.proteinG, inInclusiveRange(0, 1000));
      }
    });

    test('control characters are stripped and long text is cut', () {
      final f = _parse(
        offProduct(name: 'Cra\x00ckers\x07${'x' * 400}', brands: 'B' * 400),
      )!;
      expect(f.name.startsWith('Crackers'), isTrue);
      expect(f.name.length, 160);
      expect(f.brand.length, 120);
    });

    test('a missing or empty brand reads as "Open Food Facts"', () {
      expect(_parse(offProduct(brands: null))!.brand, 'Open Food Facts');
      expect(_parse(offProduct(brands: '  '))!.brand, 'Open Food Facts');
    });

    test('a numeric code is accepted', () {
      final f = _parse({
        'code': 1234567890123,
        'product_name': 'X',
        'nutriments': <String, dynamic>{},
      })!;
      expect(f.barcode, '1234567890123');
    });

    test('a hostile code is dropped, never passed on', () {
      final f = _parse(offProduct(code: '../../etc/passwd'))!;
      expect(f.barcode, '');
      expect(f.id, startsWith('off_'));
    });

    test('a product without a code takes the barcode that was looked up', () {
      final f = _parse(
        {'product_name': 'X', 'nutriments': <String, dynamic>{}},
        fallbackBarcode: '8888021200018',
      )!;
      expect(f.barcode, '8888021200018');
    });

    // BUG: when the product's own "code" field is present but unusable, the
    // barcode that was actually scanned is ignored and the item is left with
    // no barcode, so it is not cached under the scanned code and the next
    // scan goes to the network again.
    test('an unusable code in the answer falls back to the barcode that was looked up', () {
      final f = _parse(offProduct(code: ''), fallbackBarcode: '8888021200018')!;
      expect(f.barcode, '8888021200018');
    });

    test('unicode names survive', () {
      expect(_parse(offProduct(name: 'ミルクティー 🧋'))!.name, 'ミルクティー 🧋');
      expect(_parse(offProduct(name: 'حليب'))!.name, 'حليب');
    });
  });

  group('lookupBarcode', () {
    test('invalid barcodes are refused before any request', () async {
      const bad = ['', '   ', '123', 'abc!', '12 3', '1234.56', '../..', '😀😀😀😀'];
      for (final code in bad) {
        final r = await _lookup(forbiddenClient(), code);
        expect(r.item, isNull, reason: code);
        expect(r.error, isNotNull, reason: code);
      }
      final tooLong = await _lookup(forbiddenClient(), '9' * 65);
      expect(tooLong.error, isNotNull);
    });

    test('a barcode with letters is looked up, as the pattern allows', () async {
      final log = <http.Request>[];
      final r = await _lookup(
        fixedClient(200, {'status': 1, 'product': offProduct(code: 'AB-1234')}, log: log),
        'AB-1234',
      );
      expect(r.item!.barcode, 'AB-1234');
      expect(log.single.url.path, contains('AB-1234'));
    });

    test('spaces around and inside a typed barcode are removed before lookup', () async {
      final log = <http.Request>[];
      await _lookup(
        fixedClient(200, {'status': 1, 'product': offProduct()}, log: log),
        ' 1234 5678 90123 ',
      );
      expect(log.single.url.path, '/api/v2/product/1234567890123.json');
    });

    test('the request goes to Open Food Facts over HTTPS with a GET', () async {
      final log = <http.Request>[];
      await _lookup(
        fixedClient(200, {'status': 1, 'product': offProduct()}, log: log),
        '1234567890123',
      );
      final req = log.single;
      expect(req.method, 'GET');
      expect(req.url.scheme, 'https');
      expect(req.url.host, 'world.openfoodfacts.org');
      expect(req.headers['Accept'], 'application/json');
      expect(req.headers['User-Agent'], isNotEmpty);
    });

    test('a saved food with that barcode is returned from the cache', () async {
      final cached = sampleFood(id: 'c', name: 'Cached Bar', barcode: '1234567890123');
      final r = await _lookup(forbiddenClient(), '1234567890123', saved: [cached]);
      expect(r.fromCache, isTrue);
      expect(r.item!.name, 'Cached Bar');
      expect(r.error, isNull);
    });

    test('a found product is returned, not marked as cached', () async {
      final r = await _lookup(
        fixedClient(200, {'status': 1, 'product': offProduct()}),
        '1234567890123',
      );
      expect(r.item!.name, 'Sample Crackers');
      expect(r.fromCache, isFalse);
      expect(r.error, isNull);
    });

    test('status 0 means not found, with a message that names the barcode', () async {
      final r = await _lookup(
        fixedClient(200, {'status': 0, 'status_verbose': 'product not found'}),
        '1234567890123',
      );
      expect(r.item, isNull);
      expect(r.error, contains('1234567890123'));
    });

    test('each HTTP error status gives a message with that status and no item', () async {
      for (final status in [400, 401, 403, 404, 429, 500, 502, 503]) {
        final r = await _lookup(fixedClient(status, 'oops'), '1234567890123');
        expect(r.item, isNull, reason: '$status');
        expect(r.error, contains('$status'), reason: '$status');
      }
    });

    test('malformed bodies give a message, never an exception', () async {
      const bodies = [
        '',
        'not json',
        '{',
        '[]',
        '"text"',
        '42',
        'null',
        '{"status":1}',
        '{"status":1,"product":null}',
        '{"status":1,"product":[]}',
        '{"status":1,"product":"x"}',
        '<html><body>Bad gateway</body></html>',
      ];
      for (final body in bodies) {
        final r = await _lookup(fixedClient(200, body), '1234567890123');
        expect(r.item, isNull, reason: body);
        expect(r.error, isNotNull, reason: body);
        expect(r.error, isNotEmpty);
      }
    });

    test('a product with no name is reported as missing nutrition values', () async {
      final r = await _lookup(
        fixedClient(200, {
          'status': 1,
          'product': {'code': '1234567890123', 'nutriments': <String, dynamic>{}},
        }),
        '1234567890123',
      );
      expect(r.item, isNull);
      expect(r.error, contains('1234567890123'));
    });

    test('a thrown network error gives the cannot-reach message', () async {
      final client = MockClient((_) async => throw http.ClientException('socket closed'));
      final r = await _lookup(client, '1234567890123');
      expect(r.item, isNull);
      expect(r.error, contains('Could not reach Open Food Facts'));
    });

    test('error messages never leak the raw body', () async {
      final r = await _lookup(
        fixedClient(500, 'stack trace: secret-internal-detail'),
        '1234567890123',
      );
      expect(r.error, isNot(contains('secret-internal-detail')));
    });

    testWidgets('a server that never answers times out after about 8 seconds', (tester) async {
      final never = Completer<http.Response>();
      final service = FoodDatabaseService(client: MockClient((_) => never.future));
      BarcodeLookupResult? result;
      unawaited(
        service.lookupBarcode('1234567890123', savedFoods: const []).then((r) => result = r),
      );
      await tester.pump(const Duration(seconds: 7));
      expect(result, isNull, reason: 'still waiting at 7 s');
      await tester.pump(const Duration(seconds: 2));
      expect(result, isNotNull, reason: 'gave up by 9 s');
      expect(result!.item, isNull);
      expect(result!.error, contains('Could not reach Open Food Facts'));
    });
  });

  group('searchOpenFoodFacts', () {
    http.Client searchClient({
      required List<Map<String, dynamic>> singapore,
      required List<Map<String, dynamic>> global,
      List<http.Request>? log,
    }) => MockClient((request) async {
      log?.add(request);
      final sg = request.url.queryParameters.containsKey('countries_tags_en');
      return http.Response(
        jsonEncode({'products': sg ? singapore : global}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    List<Map<String, dynamic>> products(String prefix, int n, {int codeBase = 10000000}) => [
      for (var i = 0; i < n; i++) offProduct(code: '${codeBase + i}', name: '$prefix $i'),
    ];

    test('queries under two characters make no request', () async {
      final service = FoodDatabaseService(client: forbiddenClient());
      expect(await service.searchOpenFoodFacts(''), isEmpty);
      expect(await service.searchOpenFoodFacts(' '), isEmpty);
      expect(await service.searchOpenFoodFacts('a'), isEmpty);
      expect(await service.searchOpenFoodFacts(' a '), isEmpty);
      expect(await service.searchOpenFoodFacts('\x00\x01a'), isEmpty);
    });

    test('six or more Singapore results are returned without a global request', () async {
      final log = <http.Request>[];
      final service = FoodDatabaseService(
        client: searchClient(singapore: products('SG', 6), global: products('World', 5), log: log),
      );
      final hits = await service.searchOpenFoodFacts('milo');
      expect(hits, hasLength(6));
      expect(log, hasLength(1));
    });

    test('fewer than six Singapore results are topped up with global ones', () async {
      final log = <http.Request>[];
      final service = FoodDatabaseService(
        client: searchClient(
          singapore: products('SG', 5),
          global: products('World', 5, codeBase: 20000000),
          log: log,
        ),
      );
      final hits = await service.searchOpenFoodFacts('milo');
      expect(log, hasLength(2));
      expect(hits, hasLength(10));
      expect(hits.take(5).every((f) => f.name.startsWith('SG')), isTrue);
    });

    test('a product in both lists appears once, from the Singapore list', () async {
      final service = FoodDatabaseService(
        client: searchClient(
          singapore: [offProduct(code: '11112222', name: 'SG Milo')],
          global: [
            offProduct(code: '11112222', name: 'World Milo'),
            offProduct(code: '33334444', name: 'World Other'),
          ],
        ),
      );
      final hits = await service.searchOpenFoodFacts('milo');
      expect(hits.map((f) => f.name), ['SG Milo', 'World Other']);
    });

    test('never more than twenty results', () async {
      final service = FoodDatabaseService(
        client: searchClient(
          singapore: products('SG', 5),
          global: products('World', 60, codeBase: 20000000),
        ),
      );
      expect(await service.searchOpenFoodFacts('milo'), hasLength(20));
    });

    test('Singapore priority can be switched off', () async {
      final log = <http.Request>[];
      final service = FoodDatabaseService(
        client: searchClient(singapore: products('SG', 9), global: products('World', 3), log: log),
      );
      final hits = await service.searchOpenFoodFacts('milo', prioritizeSingapore: false);
      expect(hits.every((f) => f.name.startsWith('World')), isTrue);
      expect(log, hasLength(1));
    });

    test('the query is sent cleaned and cut to 100 characters', () async {
      final log = <http.Request>[];
      final service = FoodDatabaseService(
        client: searchClient(singapore: products('SG', 6), global: const [], log: log),
      );
      await service.searchOpenFoodFacts('  mi\x00lo ${'x' * 300}  ');
      final sent = log.single.url.queryParameters['search_terms']!;
      expect(sent.startsWith('milo x'), isTrue);
      expect(sent.length, 100);
    });

    test('special characters in a query are sent as data, not as extra parameters', () async {
      final log = <http.Request>[];
      final service = FoodDatabaseService(
        client: searchClient(singapore: products('SG', 6), global: const [], log: log),
      );
      await service.searchOpenFoodFacts('a&json=0&x=#y?z=/../');
      final url = log.single.url;
      expect(url.host, 'world.openfoodfacts.org');
      expect(url.queryParameters['search_terms'], 'a&json=0&x=#y?z=/../');
      expect(url.queryParameters['json'], '1');
      expect(url.fragment, isEmpty);
    });

    test('products that cannot be parsed are skipped, the rest are kept', () async {
      final service = FoodDatabaseService(
        client: fixedClient(200, {
          'products': [
            offProduct(code: '11112222', name: 'Good One'),
            {'code': '33334444'},
            'text',
            null,
            42,
            <dynamic>[],
            offProduct(code: '55556666', name: 'Good Two'),
          ],
        }),
      );
      final hits = await service.searchOpenFoodFacts('milo');
      expect(hits.map((f) => f.name).toSet(), {'Good One', 'Good Two'});
    });

    test('HTTP errors, malformed bodies and thrown errors all give an empty list', () async {
      for (final client in [
        fixedClient(500, 'oops'),
        fixedClient(429, '{}'),
        fixedClient(200, 'not json'),
        fixedClient(200, '[]'),
        fixedClient(200, '{"products":"none"}'),
        fixedClient(200, '{"products":null}'),
        fixedClient(200, '{}'),
        MockClient((_) async => throw http.ClientException('offline')),
      ]) {
        final service = FoodDatabaseService(client: client);
        expect(await service.searchOpenFoodFacts('milo'), isEmpty);
      }
    });

    // BUG: results are only de-duplicated between the Singapore list and the
    // global list. Two entries with the same barcode inside one answer are
    // both returned, with the same id; the Log screen keys its result rows by
    // that id (see log_screen_test.dart).
    test('the same barcode twice in one answer appears once', () async {
      final service = FoodDatabaseService(
        client: searchClient(
          singapore: [
            for (var i = 0; i < 6; i++) offProduct(code: '1000000$i', name: 'SG $i'),
            offProduct(code: '10000000', name: 'SG 0 again'),
          ],
          global: const [],
        ),
      );
      final hits = await service.searchOpenFoodFacts('milo');
      expect(hits.map((f) => f.id).toSet(), hasLength(hits.length));
    });

    testWidgets('a search that never answers gives up after about 8 seconds', (tester) async {
      final never = Completer<http.Response>();
      final service = FoodDatabaseService(client: MockClient((_) => never.future));
      List<FoodItem>? result;
      unawaited(service.searchOpenFoodFacts('milo').then((r) => result = r));
      await tester.pump(const Duration(seconds: 7));
      expect(result, isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(result, isEmpty);
    });
  });

  group('lifecycle', () {
    test('dispose leaves an injected client open for its owner', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{"products":[]}', 200);
      });
      final service = FoodDatabaseService(client: client);
      service.dispose();
      await service.searchOpenFoodFacts('milo', prioritizeSingapore: false);
      expect(calls, 1);
    });

    test('the sample barcodes are all valid barcodes', () {
      for (final s in FoodDatabaseService.sampleBarcodes) {
        expect(InputSanitizer.sanitizeBarcode(s.barcode), s.barcode);
        expect(s.label, isNotEmpty);
      }
      expect(
        FoodDatabaseService.sampleBarcodes.map((s) => s.barcode).toSet(),
        hasLength(FoodDatabaseService.sampleBarcodes.length),
      );
    });
  });
}
