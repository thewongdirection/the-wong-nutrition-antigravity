// Hydration: the water log (integer 0..20000 ml per day) and the water card
// on the Today screen.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import 'support.dart';

void main() {
  group('store', () {
    late NutritionStore store;

    setUp(() {
      store = localStore();
      addTearDown(store.dispose);
    });

    test('adds up and reports success', () async {
      expect(await store.addWater(250), isTrue);
      expect(await store.addWater(250), isTrue);
      expect(store.selectedDayWaterMl, 500);
    });

    test('never goes below zero', () async {
      await store.addWater(-250);
      expect(store.selectedDayWaterMl, 0);
      await store.addWater(100);
      await store.addWater(-250);
      expect(store.selectedDayWaterMl, 0);
    });

    test('never goes above 20,000 ml', () async {
      await store.addWater(19900);
      await store.addWater(250);
      expect(store.selectedDayWaterMl, 20000);
      await store.addWater(1 << 40);
      expect(store.selectedDayWaterMl, 20000);
    });

    test('adding zero changes nothing', () async {
      await store.addWater(750);
      await store.addWater(0);
      expect(store.selectedDayWaterMl, 750);
    });

    test('removing exactly what was added returns to zero', () async {
      await store.addWater(250);
      await store.addWater(-250);
      expect(store.selectedDayWaterMl, 0);
    });

    test('forty quick additions are all counted', () async {
      await Future.wait([for (var i = 0; i < 40; i++) store.addWater(250)]);
      expect(store.selectedDayWaterMl, 10000);
    });

    test('water does not affect calories or macros', () async {
      await store.addWater(2000);
      expect(store.selectedDayTotals.calories, 0);
      expect(store.currentWeekTotals.calories, 0);
    });

    test('listeners hear about a change', () async {
      var calls = 0;
      store.addListener(() => calls++);
      await store.addWater(250);
      expect(calls, 1);
    });
  });

  group('water card on Today', () {
    testWidgets('shows litres drunk against the goal', (tester) async {
      final store = localStore();
      addTearDown(store.dispose);
      await store.addWater(750);
      await pumpApp(tester, store);
      expect(find.text('Water Intake'), findsOneWidget);
      expect(find.text('0.75 / 2.5 L'), findsOneWidget);
    });

    testWidgets('the add button adds 250 ml per tap', (tester) async {
      final store = localStore();
      addTearDown(store.dispose);
      await pumpApp(tester, store, size: const Size(412, 1400));
      await tester.tap(find.byTooltip('Add 250 ml water'));
      await tester.pumpAndSettle();
      expect(store.selectedDayWaterMl, 250);
      expect(find.text('0.25 / 2.5 L'), findsOneWidget);
    });

    testWidgets('the remove button only shows once there is 250 ml to remove', (tester) async {
      final store = localStore();
      addTearDown(store.dispose);
      await pumpApp(tester, store, size: const Size(412, 1400));
      expect(find.byTooltip('Remove 250 ml'), findsNothing);

      await tester.tap(find.byTooltip('Add 250 ml water'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove 250 ml'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove 250 ml'));
      await tester.pumpAndSettle();
      expect(store.selectedDayWaterMl, 0);
      expect(find.byTooltip('Remove 250 ml'), findsNothing);
    });

    testWidgets('ten rapid taps without waiting add exactly 2,500 ml', (tester) async {
      final store = localStore();
      addTearDown(store.dispose);
      await pumpApp(tester, store, size: const Size(412, 1400));
      for (var i = 0; i < 10; i++) {
        await tester.tap(find.byTooltip('Add 250 ml water'));
      }
      await tester.pumpAndSettle();
      expect(store.selectedDayWaterMl, 2500);
      expect(find.text('2.50 / 2.5 L'), findsOneWidget);
    });

    testWidgets('the eight drops fill in step with the goal and stop at eight', (tester) async {
      final store = localStore();
      addTearDown(store.dispose);
      await pumpApp(tester, store, size: const Size(412, 1400));

      int filled() => tester
          .widgetList<Icon>(find.byIcon(Icons.water_drop_rounded))
          .where((i) => i.size == 16 && i.color != null)
          // The card's title icon is the same glyph at the same size; it is
          // always present, so subtract it.
          .length -
          1;

      expect(filled(), 0);
      await store.addWater(1250); // half of 2500
      await tester.pumpAndSettle();
      expect(filled(), 4);
      await store.addWater(1250);
      await tester.pumpAndSettle();
      expect(filled(), 8);
      await store.addWater(5000); // three times the goal
      await tester.pumpAndSettle();
      expect(filled(), 8);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Quick Log sheet adds 250 ml and confirms it', (tester) async {
      final store = localStore();
      addTearDown(store.dispose);
      await pumpApp(tester, store);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add 250 ml Water'));
      await tester.pumpAndSettle();
      expect(store.selectedDayWaterMl, 250);
      expect(find.text('Added 250 ml water.'), findsOneWidget);
    });

    testWidgets('water shown follows the selected day', (tester) async {
      final store = localStore();
      addTearDown(store.dispose);
      await store.addWater(500);
      await pumpApp(tester, store, size: const Size(412, 1400));
      expect(find.text('0.50 / 2.5 L'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      expect(find.text('0.00 / 2.5 L'), findsOneWidget);
      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
      expect(find.text('0.50 / 2.5 L'), findsOneWidget);
    });

    testWidgets('a water total at the 20 litre cap still lays out', (tester) async {
      final store = localStore();
      addTearDown(store.dispose);
      await store.addWater(20000);
      await pumpApp(tester, store, size: const Size(320, 640));
      expect(find.text('20.00 / 2.5 L'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
