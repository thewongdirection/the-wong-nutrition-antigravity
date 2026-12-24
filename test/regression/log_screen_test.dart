// Log screen: search, source filters, quick add, portions, custom foods,
// CSV import and live Open Food Facts results (through a fake client).
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/widgets/food_result_card.dart';

import 'support.dart';

const _tall = Size(412, 2600);
const _firstDish = 'Hainanese Chicken Rice (Steamed)';

NutritionStore _store({http.Client? foodClient}) {
  final store = localStore(foodClient: foodClient);
  addTearDown(store.dispose);
  return store;
}

Future<void> _openLog(
  WidgetTester tester,
  NutritionStore store, {
  Size size = _tall,
  MealType meal = MealType.lunch,
}) async {
  await pumpApp(tester, store, size: size);
  await openTab(tester, 'Log');
  await tester.tap(find.widgetWithText(ChoiceChip, meal.label));
  await tester.pumpAndSettle();
}

Finder get _search => find.byType(TextField).first;

/// Types a query and waits past the 420 ms debounce.
Future<void> _type(WidgetTester tester, String query) async {
  await tester.enterText(_search, query);
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

http.Response _products(List<Map<String, dynamic>> products) => http.Response(
  jsonEncode({'products': products}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// Six products, so the Singapore answer is used without a second request.
List<Map<String, dynamic>> _six(String prefix) => [
  for (var i = 0; i < 6; i++) offProduct(code: '9000000$i', name: '$prefix $i'),
];

void main() {
  group('first view', () {
    testWidgets('lists the built-in dishes with no network use', (tester) async {
      final store = _store();
      await _openLog(tester, store);
      expect(find.text('Log Meal'), findsOneWidget);
      expect(find.text('SG FoodID & Saved'), findsOneWidget);
      expect(find.text(_firstDish), findsOneWidget);
      // The list is capped at forty rows.
      expect(find.byType(FoodResultCard), findsNWidgets(40));
      for (final label in ['All Sources', 'HPB SG FoodID', 'Global / Barcode', 'My Saved']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Import CSV'), findsOneWidget);
      expect(find.text('Custom Food'), findsOneWidget);
    });

    testWidgets('each row shows calories, macros, serving and source', (tester) async {
      await _openLog(tester, _store());
      final row = find.widgetWithText(FoodResultCard, _firstDish);
      expect(find.descendant(of: row, matching: find.text('525 kcal')), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('22g P')), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('65g C')), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('20g F')), findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('1 plate (330g) · HPB SG FoodID')),
        findsOneWidget,
      );
    });

    testWidgets('a saved food is listed ahead of the built-in dishes', (tester) async {
      final store = _store();
      await store.saveCustomFood(sampleFood(id: 'mine', name: 'My Own Porridge'));
      await _openLog(tester, store);
      final mine = tester.getTopLeft(find.text('My Own Porridge')).dy;
      final builtIn = tester.getTopLeft(find.text(_firstDish)).dy;
      expect(mine, lessThan(builtIn));
    });
  });

  group('local search', () {
    testWidgets('narrows the list and counts the results', (tester) async {
      final store = _store(foodClient: fixedClient(200, {'products': <dynamic>[]}));
      await _openLog(tester, store);
      await _type(tester, 'laksa');
      final shown = tester.widgetList<FoodResultCard>(find.byType(FoodResultCard)).toList();
      expect(shown, isNotEmpty);
      expect(shown.every((c) => c.item.name.toLowerCase().contains('laksa')), isTrue);
      expect(find.text('Results (${shown.length})'), findsOneWidget);
    });

    testWidgets('is case-insensitive and ignores extra spaces', (tester) async {
      final store = _store(foodClient: fixedClient(200, {'products': <dynamic>[]}));
      await _openLog(tester, store);
      await _type(tester, '   LAKSA   ');
      expect(find.byType(FoodResultCard), findsWidgets);
    });

    testWidgets('nothing found shows the empty state with a barcode shortcut', (tester) async {
      final store = _store(foodClient: fixedClient(200, {'products': <dynamic>[]}));
      await _openLog(tester, store);
      await _type(tester, 'zzzzqqqq');
      expect(find.byType(FoodResultCard), findsNothing);
      expect(find.textContaining('No matching foods yet'), findsOneWidget);
      expect(find.text('Scan Product Barcode'), findsOneWidget);
      expect(find.text('Results (0)'), findsOneWidget);
    });

    testWidgets('clearing the search brings the full list back', (tester) async {
      final store = _store(foodClient: fixedClient(200, {'products': <dynamic>[]}));
      await _openLog(tester, store);
      await _type(tester, 'zzzzqqqq');
      await _type(tester, '');
      expect(find.text('SG FoodID & Saved'), findsOneWidget);
      expect(find.byType(FoodResultCard), findsNWidgets(40));
    });

    testWidgets('odd queries never break the screen', (tester) async {
      final store = _store(foodClient: fixedClient(200, {'products': <dynamic>[]}));
      await _openLog(tester, store);
      for (final q in [
        '(',
        '[a-z',
        r'\',
        '%%%',
        '🍜🍜🍜',
        'كبسة',
        '   ',
        'a',
        '<script>alert(1)</script>',
        'x' * 5000,
        "'; DROP TABLE meals;--",
      ]) {
        await _type(tester, q);
        expect(tester.takeException(), isNull, reason: q.length > 40 ? 'long query' : q);
      }
    });

    testWidgets('one character searches locally and makes no request', (tester) async {
      final store = _store(foodClient: forbiddenClient());
      await _openLog(tester, store);
      await _type(tester, 'k');
      expect(find.textContaining('Results ('), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('source filters', () {
    testWidgets('My Saved shows only saved foods, or the empty state', (tester) async {
      final store = _store();
      await _openLog(tester, store);
      await tester.tap(find.text('My Saved'));
      await tester.pumpAndSettle();
      expect(find.byType(FoodResultCard), findsNothing);
      expect(find.textContaining('No matching foods yet'), findsOneWidget);

      await store.saveCustomFood(sampleFood(id: 'mine', name: 'My Own Porridge'));
      await tester.pumpAndSettle();
      expect(find.byType(FoodResultCard), findsOneWidget);
      expect(find.text('My Own Porridge'), findsOneWidget);
    });

    testWidgets('HPB SG FoodID hides saved foods', (tester) async {
      final store = _store();
      await store.saveCustomFood(sampleFood(id: 'mine', name: 'My Own Porridge'));
      await _openLog(tester, store);
      await tester.tap(find.text('HPB SG FoodID'));
      await tester.pumpAndSettle();
      expect(find.text('My Own Porridge'), findsNothing);
      expect(find.text(_firstDish), findsOneWidget);
    });

    testWidgets('HPB SG FoodID and My Saved make no request while typing', (tester) async {
      final store = _store(foodClient: forbiddenClient());
      await _openLog(tester, store);
      await tester.tap(find.text('HPB SG FoodID'));
      await tester.pumpAndSettle();
      await _type(tester, 'chicken');
      await tester.tap(find.text('My Saved'));
      await tester.pumpAndSettle();
      await _type(tester, 'chicken rice');
      expect(tester.takeException(), isNull);
    });

    testWidgets('Global / Barcode shows only live results', (tester) async {
      final store = _store(foodClient: MockClient((_) async => _products(_six('Remote Milo'))));
      await _openLog(tester, store);
      await tester.tap(find.text('Global / Barcode'));
      await tester.pumpAndSettle();
      expect(find.byType(FoodResultCard), findsNothing);
      await _type(tester, 'chicken');
      final shown = tester.widgetList<FoodResultCard>(find.byType(FoodResultCard)).toList();
      expect(shown, hasLength(6));
      expect(shown.every((c) => c.item.source == FoodSource.openFoodFacts), isTrue);
    });

    testWidgets('choosing Global / Barcode with a query already typed searches at once', (
      tester,
    ) async {
      final log = <http.Request>[];
      final store = _store(
        foodClient: MockClient((r) async {
          log.add(r);
          return _products(_six('Remote Milo'));
        }),
      );
      await _openLog(tester, store);
      await tester.tap(find.text('My Saved'));
      await tester.pumpAndSettle();
      await _type(tester, 'milo');
      expect(log, isEmpty);
      await tester.tap(find.text('Global / Barcode'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(log, isNotEmpty);
      expect(find.text('Remote Milo 0'), findsOneWidget);
    });
  });

  group('live results', () {
    testWidgets('appear after local ones once the pause after typing has passed', (tester) async {
      final log = <http.Request>[];
      final store = _store(
        foodClient: MockClient((r) async {
          log.add(r);
          return _products(_six('Remote Laksa'));
        }),
      );
      await _openLog(tester, store);
      await tester.enterText(_search, 'laksa');
      await tester.pump(const Duration(milliseconds: 300));
      expect(log, isEmpty, reason: 'no request before 420 ms');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(log, hasLength(1));
      expect(find.text('Remote Laksa 0'), findsOneWidget);
      final local = tester.getTopLeft(find.textContaining('Laksa').first).dy;
      final remote = tester.getTopLeft(find.text('Remote Laksa 0')).dy;
      expect(local, lessThan(remote));
    });

    testWidgets('typing quickly sends one request, for the final text', (tester) async {
      final log = <http.Request>[];
      final store = _store(
        foodClient: MockClient((r) async {
          log.add(r);
          return _products(_six('Remote'));
        }),
      );
      await _openLog(tester, store);
      for (final q in ['mi', 'mil', 'milo']) {
        await tester.enterText(_search, q);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(log, hasLength(1));
      expect(log.single.url.queryParameters['search_terms'], 'milo');
    });

    testWidgets('a failing service leaves local results in place, without an error', (
      tester,
    ) async {
      for (final client in [
        fixedClient(500, 'oops'),
        fixedClient(200, 'not json'),
        MockClient((_) async => throw http.ClientException('offline')),
      ]) {
        final store = _store(foodClient: client);
        await _openLog(tester, store);
        await _type(tester, 'laksa');
        expect(find.byType(FoodResultCard), findsWidgets);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a service that never answers stops showing progress after the timeout', (
      tester,
    ) async {
      final store = _store(foodClient: MockClient((_) => Completer<http.Response>().future));
      await _openLog(tester, store);
      await tester.enterText(_search, 'laksa');
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.pump(const Duration(seconds: 9));
      await tester.pump(const Duration(seconds: 9));
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(FoodResultCard), findsWidgets);
    });

    testWidgets('a live product can be quick-added and counts as a barcode entry', (
      tester,
    ) async {
      final store = _store(foodClient: MockClient((_) async => _products(_six('Remote Milo'))));
      await _openLog(tester, store);
      await tester.tap(find.text('Global / Barcode'));
      await tester.pumpAndSettle();
      await _type(tester, 'milo');
      await tester.tap(find.byTooltip('Quick add Remote Milo 0'));
      await tester.pumpAndSettle();
      final e = store.allMeals.single;
      expect(e.foodName, 'Remote Milo 0');
      expect(e.calories, 450);
      expect(e.barcode, '90000000');
      expect(e.source, FoodSource.barcode);
    });

    // BUG: choosing the "HPB SG FoodID" (or "My Saved") filter does not
    // clear live Open Food Facts results that are already on screen, so
    // packaged products keep showing under a filter that excludes them.
    testWidgets('switching to HPB SG FoodID removes live products from the list', (
      tester,
    ) async {
      final store = _store(foodClient: MockClient((_) async => _products(_six('Remote Milo'))));
      await _openLog(tester, store);
      await _type(tester, 'milo');
      expect(find.text('Remote Milo 0'), findsOneWidget);
      await tester.tap(find.text('HPB SG FoodID'));
      await tester.pumpAndSettle();
      expect(find.text('Remote Milo 0'), findsNothing);
    });

    // BUG: a live search that is still in flight when the query is cleared
    // (or changed) is not cancelled or ignored. When it lands, its results
    // are shown for a query that is no longer on screen.
    testWidgets('results that arrive after the search box was cleared are dropped', (
      tester,
    ) async {
      final pending = Completer<http.Response>();
      final store = _store(foodClient: MockClient((_) => pending.future));
      await _openLog(tester, store);
      await tester.tap(find.text('Global / Barcode'));
      await tester.pumpAndSettle();
      await tester.enterText(_search, 'milo');
      await tester.pump(const Duration(milliseconds: 500));

      await tester.enterText(_search, '');
      await tester.pump();
      pending.complete(_products(_six('Stale Milo')));
      await tester.pumpAndSettle();
      expect(find.text('Stale Milo 0'), findsNothing);
    });

    // BUG: same cause. An older, slower answer overwrites a newer one.
    testWidgets('an older answer never replaces a newer one', (tester) async {
      final slow = Completer<http.Response>();
      final store = _store(
        foodClient: MockClient((r) {
          final q = r.url.queryParameters['search_terms'];
          return q == 'mi' ? slow.future : Future.value(_products(_six('Fresh Milo')));
        }),
      );
      await _openLog(tester, store);
      await tester.tap(find.text('Global / Barcode'));
      await tester.pumpAndSettle();
      await tester.enterText(_search, 'mi');
      await tester.pump(const Duration(milliseconds: 500));
      await _type(tester, 'milo');
      expect(find.text('Fresh Milo 0'), findsOneWidget);

      slow.complete(_products(_six('Old Mi')));
      await tester.pumpAndSettle();
      expect(find.text('Fresh Milo 0'), findsOneWidget);
      expect(find.text('Old Mi 0'), findsNothing);
    });
  });

  group('quick add', () {
    testWidgets('logs one serving to the chosen meal and confirms it', (tester) async {
      final store = _store();
      await _openLog(tester, store, meal: MealType.dinner);
      await tester.tap(find.byTooltip('Quick add $_firstDish'));
      await tester.pumpAndSettle();

      final e = store.selectedDayMeals.single;
      expect(e.mealType, MealType.dinner);
      expect(e.foodName, _firstDish);
      expect(e.servings, 1);
      expect(e.calories, 525);
      expect(e.source, FoodSource.sgFoodId);
      expect(find.text('Added $_firstDish (525 kcal) to Dinner'), findsOneWidget);
      expect(find.text('Dinner · 525 kcal added'), findsOneWidget);
    });

    testWidgets('five quick taps log five servings and the running total follows', (
      tester,
    ) async {
      final store = _store();
      await _openLog(tester, store);
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byTooltip('Quick add $_firstDish'));
      }
      await tester.pumpAndSettle();
      expect(store.selectedDayMeals, hasLength(5));
      expect(store.allMeals.map((m) => m.id).toSet(), hasLength(5));
      expect(store.selectedDayTotals.calories, 2625);
      expect(find.text('Lunch · 2625 kcal added'), findsOneWidget);
    });

    testWidgets('Done returns to Today and clears the running total', (tester) async {
      final store = _store();
      await _openLog(tester, store);
      await tester.tap(find.byTooltip('Quick add $_firstDish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text("Today's Meals"), findsOneWidget);
      expect(find.text(_firstDish), findsOneWidget);

      await openTab(tester, 'Log');
      expect(find.textContaining('kcal added'), findsNothing);
    });

    testWidgets('changing the meal sends the next food to the new meal', (tester) async {
      final store = _store();
      await _openLog(tester, store, meal: MealType.breakfast);
      await tester.tap(find.byTooltip('Quick add $_firstDish'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Snacks'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Quick add $_firstDish'));
      await tester.pumpAndSettle();
      expect(store.allMeals.map((m) => m.mealType).toSet(), {MealType.breakfast, MealType.snack});
    });

    testWidgets('going over the goal says so in the confirmation', (tester) async {
      final store = _store();
      await store.saveProfile(store.profile.copyWith(dailyCalorieGoal: 800));
      await _openLog(tester, store);
      await tester.tap(find.byTooltip('Quick add $_firstDish'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      // 525 of 800 kcal is under the 90% warning line: plain confirmation.
      expect(find.textContaining('Added $_firstDish'), findsOneWidget);
      await tester.tap(find.byTooltip('Quick add $_firstDish'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Daily Calories target exceeded by 250 kcal'),
        findsWidgets,
      );
    });

    testWidgets('on a wide window the running total sits beside the list', (tester) async {
      final store = _store();
      await _openLog(tester, store, size: const Size(1280, 900));
      await tester.tap(find.byTooltip('Quick add $_firstDish').first);
      await tester.pumpAndSettle();
      expect(find.text('Lunch · 525 kcal added'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('portion sheet', () {
    testWidgets('opens from a row and shows the food at one serving', (tester) async {
      await _openLog(tester, _store());
      await tester.tap(find.text(_firstDish));
      await tester.pumpAndSettle();
      expect(find.text('Add 525 kcal to Lunch'), findsOneWidget);
      for (final m in ['0.5x', '0.75x', '1.0x', '1.5x', '2.0x']) {
        expect(find.widgetWithText(ChoiceChip, m), findsOneWidget);
      }
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '1.0x')).selected, isTrue);
    });

    testWidgets('each multiplier rescales the numbers and what gets logged', (tester) async {
      const expected = {'0.5x': 263, '0.75x': 394, '1.5x': 788, '2.0x': 1050};
      for (final entry in expected.entries) {
        final store = _store();
        await _openLog(tester, store);
        await tester.tap(find.text(_firstDish));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, entry.key));
        await tester.pumpAndSettle();
        expect(find.text('Add ${entry.value} kcal to Lunch'), findsOneWidget);
        await tester.tap(find.text('Add ${entry.value} kcal to Lunch'));
        await tester.pumpAndSettle();

        final e = store.selectedDayMeals.single;
        expect(e.servings, double.parse(entry.key.replaceAll('x', '')));
        expect(e.calories.round(), entry.value);
        expect(find.text('Add ${entry.value} kcal to Lunch'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('closing the sheet without adding logs nothing', (tester) async {
      final store = _store();
      await _openLog(tester, store, size: const Size(412, 915));
      await tester.tap(find.text(_firstDish));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 20)); // the scrim above the sheet
      await tester.pumpAndSettle();
      expect(find.textContaining('Add 525 kcal'), findsNothing);
      expect(store.allMeals, isEmpty);
    });
  });

  group('custom food', () {
    Future<void> openDialog(WidgetTester tester) async {
      await tester.tap(find.text('Custom Food'));
      await tester.pumpAndSettle();
      expect(find.text('Create Custom Food'), findsOneWidget);
    }

    Future<void> fill(
      WidgetTester tester, {
      required String name,
      String calories = '',
      String? protein,
      String? carbs,
      String? fat,
      String? serving,
    }) async {
      Finder field(String label) => find.widgetWithText(TextField, label);
      await tester.enterText(field('Food Name'), name);
      await tester.enterText(field('Calories (kcal)'), calories);
      if (protein != null) await tester.enterText(field('Protein (g)'), protein);
      if (carbs != null) await tester.enterText(field('Carbs (g)'), carbs);
      if (fat != null) await tester.enterText(field('Fat (g)'), fat);
      if (serving != null) await tester.enterText(field('Serving Size'), serving);
      await tester.tap(find.text('Save & Log Food'));
      await tester.pumpAndSettle();
    }

    testWidgets('saves to the library and logs one serving', (tester) async {
      final store = _store();
      await _openLog(tester, store, meal: MealType.snack);
      await openDialog(tester);
      await fill(
        tester,
        name: 'Protein Shake',
        calories: '180.5',
        protein: '30',
        carbs: '8',
        fat: '2.5',
        serving: '1 bottle',
      );

      final saved = store.savedFoods.single;
      expect(saved.name, 'Protein Shake');
      expect(saved.source, FoodSource.custom);
      expect(saved.servingLabel, '1 bottle');
      final e = store.selectedDayMeals.single;
      expect(e.mealType, MealType.snack);
      expect(e.calories, 180.5);
      expect(e.proteinG, 30);
      expect(e.fatG, 2.5);
      expect(find.text('Create Custom Food'), findsNothing);
      expect(find.textContaining('Added Protein Shake'), findsOneWidget);
    });

    testWidgets('an empty or blank name saves nothing and keeps the form open', (tester) async {
      final store = _store();
      await _openLog(tester, store);
      await openDialog(tester);
      for (final name in ['', '    ', '\u0000']) {
        await fill(tester, name: name, calories: '100');
        expect(store.savedFoods, isEmpty);
        expect(store.allMeals, isEmpty);
        expect(find.text('Create Custom Food'), findsOneWidget);
      }
    });

    testWidgets('empty or non-numeric numbers count as zero', (tester) async {
      final store = _store();
      await _openLog(tester, store);
      await openDialog(tester);
      await fill(tester, name: 'Mystery Tea', calories: '', protein: 'abc', carbs: '', fat: '1,5');
      final e = store.selectedDayMeals.single;
      expect(e.calories, 0);
      expect(e.proteinG, 0);
      expect(e.carbsG, 0);
      expect(find.textContaining('Added Mystery Tea (0 kcal)'), findsOneWidget);
    });

    testWidgets('unicode names and a 500 character name are accepted, cut at 160', (
      tester,
    ) async {
      final store = _store();
      await _openLog(tester, store);
      await openDialog(tester);
      await fill(tester, name: '自家製ラーメン 🍜', calories: '600');
      expect(store.savedFoods.first.name, '自家製ラーメン 🍜');
      await openDialog(tester);
      await fill(tester, name: 'n' * 500, calories: '10');
      expect(store.savedFoods.first.name.length, 160);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty serving falls back to "1 serving"', (tester) async {
      final store = _store();
      await _openLog(tester, store);
      await openDialog(tester);
      await fill(tester, name: 'Plain Rice', calories: '200', serving: '   ');
      expect(store.savedFoods.single.servingLabel, '1 serving');
    });

    testWidgets('a saved custom food is found by search straight away', (tester) async {
      final store = _store(foodClient: fixedClient(200, {'products': <dynamic>[]}));
      await _openLog(tester, store);
      await openDialog(tester);
      await fill(tester, name: 'Grandma Soup', calories: '250');
      await _type(tester, 'grandma');
      expect(find.widgetWithText(FoodResultCard, 'Grandma Soup'), findsOneWidget);
    });

    // BUG: the custom food form passes typed numbers through unchecked
    // (the meal photo form clamps the same fields to 0..10000). A negative
    // number is accepted, shown as a negative amount added, and lowers the
    // day's total.
    testWidgets('negative numbers are not accepted as typed', (tester) async {
      final store = _store();
      await store.logFood(food: sampleFood(calories: 300), mealType: MealType.lunch);
      await _openLog(tester, store);
      await openDialog(tester);
      await fill(tester, name: 'Negative Snack', calories: '-500', protein: '-20');
      expect(find.textContaining('-500 kcal'), findsNothing);
      expect(store.selectedDayTotals.calories, greaterThanOrEqualTo(300));
      expect(store.selectedDayTotals.proteinG, greaterThanOrEqualTo(0));
    });

    // BUG: same form. A value beyond the documented bound for a saved food
    // (calories 0..10000) is kept and announced as typed, while the cloud
    // copy is clamped, so the confirmation and the running total disagree
    // with what is stored.
    testWidgets('calories beyond the 10,000 bound are clamped', (tester) async {
      final store = _store();
      await _openLog(tester, store);
      await openDialog(tester);
      await fill(tester, name: 'Giant Feast', calories: '999999');
      expect(find.textContaining('999999 kcal'), findsNothing);
      expect(store.savedFoods.single.calories, lessThanOrEqualTo(10000));
    });
  });

  group('CSV import', () {
    const header = 'Food Name,Serving,Energy (kcal),Protein (g),Carbohydrate (g),Total Fat (g)';

    Future<void> import(WidgetTester tester, String csv) async {
      await tester.tap(find.text('Import CSV'));
      await tester.pumpAndSettle();
      expect(find.text('Import HPB SG FoodID CSV'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, csv);
      await tester.tap(find.text('Import to Library'));
      await tester.pumpAndSettle();
    }

    testWidgets('imports rows into the saved library and says how many', (tester) async {
      final store = _store();
      await _openLog(tester, store);
      await import(tester, '$header\nFish Soup Bee Hoon,1 bowl,390,27,55,6.2\nKway Chap,1 set,650,30,60,30');
      expect(store.savedFoods.map((f) => f.name).toSet(), {'Fish Soup Bee Hoon', 'Kway Chap'});
      expect(find.text('Imported 2 SG FoodID items to your synced library.'), findsOneWidget);
      expect(store.allMeals, isEmpty, reason: 'importing does not log anything');
    });

    testWidgets('at most 25 rows are saved from one import', (tester) async {
      final store = _store();
      await _openLog(tester, store);
      final rows = [for (var i = 0; i < 60; i++) 'Dish $i,1,100,1,1,1'].join('\n');
      await import(tester, '$header\n$rows');
      expect(store.savedFoods, hasLength(25));
      expect(find.text('Imported 25 SG FoodID items to your synced library.'), findsOneWidget);
    });

    testWidgets('text that is not a table reports no valid rows and saves nothing', (
      tester,
    ) async {
      final store = _store();
      await _openLog(tester, store);
      for (final csv in ['', 'hello', header, 'a,b,c\n1,2,3']) {
        await import(tester, csv);
        expect(find.text('No valid SG FoodID rows found in CSV.'), findsOneWidget);
        expect(store.savedFoods, isEmpty);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('a formula in a name is neutralised before it is saved', (tester) async {
      final store = _store();
      await _openLog(tester, store);
      await import(tester, '$header\n"=cmd|calc",1,100,1,1,1');
      expect(store.savedFoods.single.name, 'cmd|calc');
    });
  });

  group('shortcuts', () {
    testWidgets('the camera and barcode buttons in the search box open their sheets', (
      tester,
    ) async {
      await _openLog(tester, _store(), size: const Size(412, 915));
      await tester.tap(find.byTooltip('Log by meal photo'));
      await tester.pumpAndSettle();
      expect(find.text('Snap & Analyze Meal Photo'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Scan barcode'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Scan Barcode'), findsOneWidget);
    });
  });
}
