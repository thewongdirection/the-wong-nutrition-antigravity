// Barcode sheet with manual entry: validation, lookup results, errors,
// portions, meal choice and logging. Camera scanning itself needs a device.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/food_database_service.dart';
import 'package:the_wong_nutrition/services/local_key_storage.dart';
import 'package:the_wong_nutrition/services/meal_photo_analyzer.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import 'support.dart';

const _code = '1234567890123';

NutritionStore _store(http.Client client) {
  final store = localStore(foodClient: client);
  addTearDown(store.dispose);
  return store;
}

http.Client _found({List<http.Request>? log, Map<String, dynamic>? product}) =>
    fixedClient(200, {'status': 1, 'product': product ?? offProduct()}, log: log);

/// Opens the sheet from the Today screen's Barcode tile.
Future<void> _openSheet(WidgetTester tester, NutritionStore store) async {
  await pumpApp(tester, store, size: const Size(412, 1800));
  await tester.tap(find.text('Barcode'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  expect(find.text('Scan Barcode'), findsOneWidget);
}

Future<void> _lookup(WidgetTester tester, String code) async {
  await tester.enterText(find.widgetWithText(TextField, 'Enter EAN / UPC barcode...'), code);
  await tester.tap(find.text('Lookup'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// A store whose writes take a while, as a cloud write does on a slow link.
class _SlowStore extends NutritionStore {
  _SlowStore(http.Client client)
    : super(
        enableFirebase: false,
        foodDb: FoodDatabaseService(client: client),
        photoAnalyzer: MealPhotoAnalyzerService(
          client: fixedClient(503, '{}'),
          apiBaseUrl: fakeBaseUrl,
          secretStore: MemorySecretStore(),
        ),
      );

  @override
  Future<List<MacroAlert>> logFood({
    required FoodItem food,
    required MealType mealType,
    double servings = 1.0,
    String photoDataUrl = '',
    bool cacheFoodInLibrary = false,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return super.logFood(
      food: food,
      mealType: mealType,
      servings: servings,
      photoDataUrl: photoDataUrl,
      cacheFoodInLibrary: cacheFoodInLibrary,
    );
  }
}

void main() {
  group('opening', () {
    testWidgets('offers manual entry and the five sample barcodes', (tester) async {
      await _openSheet(tester, _store(forbiddenClient()));
      expect(find.text('Lookup'), findsOneWidget);
      expect(find.text('Quick Test Barcodes'), findsOneWidget);
      expect(find.byType(ActionChip), findsNWidgets(5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the camera can be switched off for manual entry and back on', (tester) async {
      await _openSheet(tester, _store(forbiddenClient()));
      await tester.tap(find.byTooltip('Switch to manual entry'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byTooltip('Use camera'), findsOneWidget);
      await tester.tap(find.byTooltip('Use camera'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byTooltip('Switch to manual entry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('validation', () {
    testWidgets('invalid barcodes show a message and make no request', (tester) async {
      await _openSheet(tester, _store(forbiddenClient()));
      for (final bad in ['', '12', '123', '12 3', 'abc!', '1234.5', '../../x', '9' * 65, '😀😀😀😀']) {
        await _lookup(tester, bad);
        expect(
          find.text('Please enter a valid barcode (4–64 digits).'),
          findsOneWidget,
          reason: bad,
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('spaces in a typed barcode are removed and the cleaned code is shown', (
      tester,
    ) async {
      final log = <http.Request>[];
      await _openSheet(tester, _store(_found(log: log)));
      await _lookup(tester, ' 1234 5678 90123 ');
      expect(log.single.url.path, contains(_code));
      expect(find.widgetWithText(TextField, _code), findsOneWidget);
    });

    testWidgets('a barcode at each length limit is looked up', (tester) async {
      final log = <http.Request>[];
      await _openSheet(tester, _store(fixedClient(200, {'status': 0}, log: log)));
      await _lookup(tester, '1234');
      await _lookup(tester, '9' * 64);
      expect(log, hasLength(2));
    });
  });

  group('lookup result', () {
    testWidgets('a found product shows its name, brand, serving, grade and numbers', (
      tester,
    ) async {
      await _openSheet(tester, _store(_found(product: offProduct(grade: 'b'))));
      await _lookup(tester, _code);
      expect(find.text('Sample Crackers'), findsOneWidget);
      expect(find.text('Sample Brand · 100g'), findsOneWidget);
      expect(find.text('Grade B'), findsOneWidget);
      expect(find.text('450'), findsOneWidget);
      expect(find.text('9g'), findsOneWidget);
      expect(find.text('70g'), findsOneWidget);
      expect(find.text('15g'), findsOneWidget);
      expect(find.text('Log 450 kcal'), findsOneWidget);
    });

    testWidgets('a barcode already in the saved library is marked Cached, with no request', (
      tester,
    ) async {
      final store = _store(forbiddenClient());
      await store.saveCustomFood(
        sampleFood(id: 'c', name: 'Cached Bar', brand: 'Sample Brand', barcode: _code),
      );
      await _openSheet(tester, store);
      await _lookup(tester, _code);
      expect(find.text('Cached Bar'), findsOneWidget);
      expect(find.textContaining('· Cached'), findsOneWidget);
    });

    testWidgets('not found, server errors and bad answers each show a message', (tester) async {
      final cases = <http.Client, String>{
        fixedClient(200, {'status': 0}): 'No product found for barcode $_code',
        fixedClient(404, 'x'): 'HTTP 404',
        fixedClient(500, 'x'): 'HTTP 500',
        fixedClient(429, 'x'): 'HTTP 429',
        fixedClient(200, 'not json'): 'Could not reach Open Food Facts',
        fixedClient(200, '[]'): 'Unexpected nutrition database response',
        fixedClient(200, {
          'status': 1,
          'product': {'code': _code, 'nutriments': <String, dynamic>{}},
        }): 'missing nutrition values',
        MockClient((_) async => throw http.ClientException('offline')):
            'Could not reach Open Food Facts',
      };
      for (final entry in cases.entries) {
        final store = _store(entry.key);
        await _openSheet(tester, store);
        await _lookup(tester, _code);
        expect(find.textContaining(entry.value), findsOneWidget, reason: entry.value);
        expect(find.textContaining('Log '), findsNothing);
        expect(store.allMeals, isEmpty);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a lookup that never answers shows progress, then a message after the timeout', (
      tester,
    ) async {
      final store = _store(MockClient((_) => Completer<http.Response>().future));
      await _openSheet(tester, store);
      await _lookup(tester, _code);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // The Lookup button is off while a lookup runs.
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Lookup')).onPressed, isNull);
      await tester.pump(const Duration(seconds: 9));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('Could not reach Open Food Facts'), findsOneWidget);
    });

    testWidgets('a sample barcode chip looks that barcode up', (tester) async {
      final log = <http.Request>[];
      await _openSheet(tester, _store(fixedClient(200, {'status': 0}, log: log)));
      final sample = FoodDatabaseService.sampleBarcodes.first;
      await tester.tap(find.widgetWithText(ActionChip, sample.label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(log.single.url.path, contains(sample.barcode));
    });

    testWidgets('an error clears when the next lookup succeeds', (tester) async {
      var calls = 0;
      final store = _store(
        MockClient((_) async {
          calls++;
          return calls == 1
              ? http.Response('x', 500)
              : http.Response(
                  '{"status":1,"product":{"code":"$_code","product_name":"Second Try","nutriments":{"energy-kcal_100g":100}}}',
                  200,
                );
        }),
      );
      await _openSheet(tester, store);
      await _lookup(tester, _code);
      expect(find.textContaining('HTTP 500'), findsOneWidget);
      await _lookup(tester, _code);
      expect(find.textContaining('HTTP 500'), findsNothing);
      expect(find.text('Second Try'), findsOneWidget);
    });

    testWidgets('long and unicode product names lay out', (tester) async {
      final store = _store(
        _found(product: offProduct(name: '${'超长的产品名称 🧋 ' * 12}end', brands: 'علامة تجارية ' * 8)),
      );
      await _openSheet(tester, store);
      await _lookup(tester, _code);
      expect(find.textContaining('Log '), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('logging', () {
    testWidgets('logs one serving as a barcode entry and confirms on Today', (tester) async {
      final store = _store(_found());
      await _openSheet(tester, store);
      await _lookup(tester, _code);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Snacks'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Snacks'));
      await tester.pump();
      await tester.tap(find.text('Log 450 kcal'));
      await tester.pumpAndSettle();

      final e = store.selectedDayMeals.single;
      expect(e.foodName, 'Sample Crackers');
      expect(e.source, FoodSource.barcode);
      expect(e.barcode, _code);
      expect(e.mealType, MealType.snack);
      expect(e.servings, 1);
      expect(e.calories, 450);
      expect(find.text('Scan Barcode'), findsNothing);
      expect(find.text('Logged scanned item to Snacks.'), findsOneWidget);
    });

    testWidgets('each portion rescales the numbers and what is logged', (tester) async {
      const expected = {'0.5x': 225, '1.5x': 675, '2.0x': 900};
      for (final entry in expected.entries) {
        final store = _store(_found());
        await _openSheet(tester, store);
        await _lookup(tester, _code);
        await tester.tap(find.widgetWithText(ChoiceChip, entry.key));
        await tester.pump();
        expect(find.text('Log ${entry.value} kcal'), findsOneWidget);
        await tester.tap(find.text('Log ${entry.value} kcal'));
        await tester.pumpAndSettle();
        expect(store.selectedDayMeals.single.calories, entry.value);
        expect(store.selectedDayMeals.single.servings, double.parse(entry.key.replaceAll('x', '')));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('Scan Again clears the product without logging', (tester) async {
      final store = _store(_found());
      await _openSheet(tester, store);
      await _lookup(tester, _code);
      await tester.tap(find.text('Scan Again'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Sample Crackers'), findsNothing);
      expect(find.widgetWithText(TextField, _code), findsNothing);
      expect(store.allMeals, isEmpty);
    });

    testWidgets('going over a goal shows the alert instead of the plain confirmation', (
      tester,
    ) async {
      final store = _store(_found());
      await store.saveProfile(store.profile.copyWith(dailyCalorieGoal: 800));
      await _openSheet(tester, store);
      await _lookup(tester, _code);
      await tester.tap(find.widgetWithText(ChoiceChip, '2.0x'));
      await tester.pump();
      await tester.tap(find.text('Log 900 kcal'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Daily Calories target exceeded by 100 kcal'), findsWidgets);
    });

    // BUG: the Log button stays active while the entry is being saved. With
    // a slow save (a cloud write on a poor connection) a second tap logs the
    // food twice, and its second "close" removes the screen underneath the
    // sheet as well. The meal photo sheet guards against this; this one
    // does not.
    testWidgets('a second tap while the first is still saving logs the food once', (
      tester,
    ) async {
      final store = _SlowStore(_found());
      addTearDown(store.dispose);
      await _openSheet(tester, store);
      await _lookup(tester, _code);
      await tester.tap(find.text('Log 450 kcal'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Log 450 kcal'), warnIfMissed: false);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(store.allMeals, hasLength(1));
      expect(find.text('The Wong Nutrition'), findsOneWidget, reason: 'Today is still on screen');
    });
  });
}
